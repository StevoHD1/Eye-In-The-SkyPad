import SRTHaishinKit
import SwiftUI

/// Edits a draft copy of the settings; nothing reconnects until "Apply" is tapped.
struct SettingsView: View {
    @EnvironmentObject private var store: SettingsStore
    @EnvironmentObject private var sender: ReturnFeedSender
    @Environment(\.dismiss) private var dismiss

    @State private var draft = AppSettings()
    @State private var tab = Tab.multiview

    enum Tab: String, CaseIterable, Identifiable {
        case multiview = "Multiview"
        case returnFeed = "Return Feed"
        case camera = "Camera"
        case display = "Display"
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Section", selection: $tab) {
                    ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)

                switch tab {
                case .multiview: multiviewSection
                case .returnFeed: returnSection
                case .camera: cameraSection
                case .display: displaySection
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        store.settings = draft
                        dismiss()
                    }
                    .disabled(draft == store.settings)
                }
            }
        }
        .onAppear {
            draft = store.settings
            sender.refreshCameras()
        }
    }

    // MARK: - Multiview

    @ViewBuilder private var multiviewSection: some View {
        Section {
            Toggle("Receive multiview", isOn: $draft.multiview.enabled)
        } footer: {
            Text("The multiview is generated upstream and sent to this iPad over SRT.")
        }
        SRTEndpointEditor(endpoint: $draft.multiview.endpoint, role: "Multiview source")
        Section("Playback") {
            Stepper(value: $draft.multiview.playbackBufferMs, in: 0...1000, step: 50) {
                LabeledContent("Playback buffer", value: "\(draft.multiview.playbackBufferMs) ms")
            }
            Toggle("Play multiview audio", isOn: $draft.multiview.playAudio)
        }
    }

    // MARK: - Return feed

    @ViewBuilder private var returnSection: some View {
        Section {
            Toggle("Send return feed", isOn: $draft.returnFeed.enabled)
        } footer: {
            Text("Publishes the iPad camera as MPEG-TS over SRT to a receiving device.")
        }
        SRTEndpointEditor(endpoint: $draft.returnFeed.endpoint, role: "Return feed destination")
        Section("Video encoder") {
            Picker("Codec", selection: $draft.returnFeed.encoder.codec) {
                ForEach(VideoCodecChoice.allCases) { Text($0.label).tag($0) }
            }
            Stepper(value: $draft.returnFeed.encoder.videoBitrateKbps, in: 500...50000, step: 500) {
                LabeledContent("Bitrate", value: String(format: "%.1f Mb/s", Double(draft.returnFeed.encoder.videoBitrateKbps) / 1000))
            }
            Stepper(value: $draft.returnFeed.encoder.keyframeIntervalSeconds, in: 1...10) {
                LabeledContent("Keyframe interval", value: "\(draft.returnFeed.encoder.keyframeIntervalSeconds) s")
            }
            Toggle("Low-latency rate control", isOn: $draft.returnFeed.encoder.lowLatencyRateControl)
        }
        Section {
            Toggle("Include microphone", isOn: $draft.returnFeed.encoder.includeAudio)
            if draft.returnFeed.encoder.includeAudio {
                Picker("Audio bitrate", selection: $draft.returnFeed.encoder.audioBitrateKbps) {
                    ForEach([64, 96, 128, 192, 256], id: \.self) { Text("\($0) kb/s").tag($0) }
                }
            }
        } header: {
            Text("Audio (AAC)")
        } footer: {
            if draft.returnFeed.encoder.includeAudio && draft.multiview.playAudio {
                Text("Multiview audio is playing on the speaker and may be picked up by the microphone. Use headphones to avoid echo.")
            }
        }
    }

    // MARK: - Camera

    @ViewBuilder private var cameraSection: some View {
        Section("Camera") {
            Picker("Camera", selection: $draft.returnFeed.camera.deviceID) {
                Text("Front (default)").tag("")
                ForEach(sender.cameras) { Text($0.name).tag($0.id) }
            }
            Picker("Resolution", selection: $draft.returnFeed.camera.resolution) {
                ForEach(ResolutionChoice.allCases) { Text($0.label).tag($0) }
            }
            Picker("Frame rate", selection: $draft.returnFeed.camera.frameRate) {
                ForEach([24.0, 25.0, 29.97, 30.0, 50.0, 59.94, 60.0], id: \.self) { fps in
                    Text(fps.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(fps)) fps" : String(format: "%.2f fps", fps)).tag(fps)
                }
            }
            Picker("Stabilization", selection: $draft.returnFeed.camera.stabilization) {
                ForEach(StabilizationChoice.allCases) { Text($0.label).tag($0) }
            }
        }
        Section {
            Toggle("Center Stage", isOn: $draft.returnFeed.camera.centerStage)
        } footer: {
            Text("Keeps you framed as you move. Supported on the front camera of most current iPads; it can limit frame rate to 30 fps.")
        }
        Section("Image") {
            VStack(alignment: .leading) {
                LabeledContent("Zoom", value: String(format: "%.1f×", draft.returnFeed.camera.zoom))
                Slider(value: $draft.returnFeed.camera.zoom, in: 1...5, step: 0.1)
            }
            VStack(alignment: .leading) {
                LabeledContent("Exposure", value: String(format: "%+.1f EV", draft.returnFeed.camera.exposureBias))
                Slider(value: $draft.returnFeed.camera.exposureBias, in: -3...3, step: 0.1)
            }
        }
        Section {
            Toggle("Mirror return feed", isOn: $draft.returnFeed.camera.mirrorOutput)
            Toggle("Mirror self-view", isOn: $draft.returnFeed.camera.mirrorSelfView)
        } header: {
            Text("Mirroring")
        } footer: {
            Text("The return feed is normally sent un-mirrored so text reads correctly; the self-view can be mirrored like a mirror.")
        }
    }

    // MARK: - Display

    @ViewBuilder private var displaySection: some View {
        Section("Multiview display") {
            Picker("Scaling", selection: $draft.multiview.fit) {
                ForEach(VideoFit.allCases) { Text($0.label).tag($0) }
            }
            Toggle("Show self-view", isOn: $draft.showSelfView)
            Toggle("Show link statistics", isOn: $draft.showStats)
        }
        Section("About") {
            LabeledContent("SRT library", value: SRTConnection.version)
            Text("Tap the screen to show the controls. Drag the self-view to any corner; double-tap it to resize.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

/// Shared editor for an SRT endpoint (mode, address, latency, encryption, stream ID).
struct SRTEndpointEditor: View {
    @Binding var endpoint: SRTEndpointSettings
    let role: String

    var body: some View {
        Section {
            Picker("Mode", selection: $endpoint.mode) {
                ForEach(SRTConnectionMode.allCases) { Text($0.label).tag($0) }
            }
            if endpoint.mode != .listener {
                TextField("Host or IP", text: $endpoint.host)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            LabeledContent(endpoint.mode == .listener ? "Listen port" : "Port") {
                TextField("Port", value: $endpoint.port, format: .number.grouping(.never))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
            }
            if endpoint.mode == .listener {
                LabeledContent("This iPad", value: NetworkInfo.localIPAddresses().joined(separator: ", "))
            }
        } header: {
            Text(role)
        } footer: {
            switch endpoint.mode {
            case .caller: Text("The iPad connects out to the remote device, which must be in listener mode.")
            case .listener: Text("The iPad waits for the remote device to connect in caller mode.")
            case .rendezvous: Text("Both sides connect to each other using the same port.")
            }
        }

        Section("SRT") {
            Stepper(value: $endpoint.latencyMs, in: 20...8000, step: 10) {
                LabeledContent("Latency", value: "\(endpoint.latencyMs) ms")
            }
            Stepper(value: $endpoint.connectTimeoutMs, in: 500...30000, step: 500) {
                LabeledContent("Connect timeout", value: "\(endpoint.connectTimeoutMs) ms")
            }
            Toggle("Auto-reconnect", isOn: $endpoint.autoReconnect)
            TextField("Stream ID (optional)", text: $endpoint.streamID)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        }

        Section {
            SecureField("Passphrase (optional)", text: $endpoint.passphrase)
            if !endpoint.passphrase.isEmpty {
                Picker("Key length", selection: $endpoint.keyLength) {
                    ForEach(SRTKeyLength.allCases) { Text($0.label).tag($0) }
                }
            }
        } header: {
            Text("Encryption")
        } footer: {
            if !endpoint.isPassphraseValid {
                Text("Passphrase must be 10–79 characters.").foregroundStyle(.red)
            }
        }
    }
}
