import HaishinKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: SettingsStore
    @EnvironmentObject private var receiver: MultiviewReceiver
    @EnvironmentObject private var sender: ReturnFeedSender

    @State private var showControls = true
    @State private var showSettings = false
    @State private var hideTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // Full-screen multiview.
            MTHKViewRepresentable(previewSource: receiver, videoGravity: store.settings.multiview.fit.gravity)
                .ignoresSafeArea()

            if !receiver.state.isLive {
                NoSignalView(state: receiver.state)
            }

            if store.settings.showSelfView {
                SelfViewOverlay()
            }

            if showControls {
                ControlsOverlay(showSettings: $showSettings)
                    .transition(.opacity)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { toggleControls() }
        .sheet(isPresented: $showSettings, onDismiss: scheduleHide) {
            SettingsView()
                .environmentObject(store)
                .environmentObject(sender)
        }
        .onAppear(perform: scheduleHide)
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            // Read the interface orientation once the rotation has settled.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
                    sender.updateOrientation(scene.effectiveGeometry.interfaceOrientation)
                }
            }
        }
    }

    private func toggleControls() {
        withAnimation(.easeInOut(duration: 0.2)) { showControls.toggle() }
        scheduleHide()
    }

    private func scheduleHide() {
        hideTask?.cancel()
        guard showControls, !showSettings else { return }
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, !showSettings else { return }
            withAnimation(.easeInOut(duration: 0.4)) { showControls = false }
        }
    }
}

private struct NoSignalView: View {
    let state: FeedState

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "rectangle.split.3x3")
                .font(.system(size: 64, weight: .thin))
            Text("No multiview signal")
                .font(.title2.weight(.semibold))
            Text(state.label)
                .font(.callout.monospaced())
                .foregroundStyle(.secondary)
        }
        .foregroundStyle(.white.opacity(0.8))
        .allowsHitTesting(false)
    }
}

private struct ControlsOverlay: View {
    @EnvironmentObject private var store: SettingsStore
    @EnvironmentObject private var receiver: MultiviewReceiver
    @EnvironmentObject private var sender: ReturnFeedSender
    @Binding var showSettings: Bool

    var body: some View {
        VStack {
            HStack(alignment: .top, spacing: 12) {
                FeedPill(
                    title: "MULTIVIEW",
                    systemImage: "arrow.down.circle.fill",
                    state: receiver.state,
                    stats: store.settings.showStats ? receiver.stats : nil
                )
                FeedPill(
                    title: "RETURN",
                    systemImage: "arrow.up.circle.fill",
                    state: sender.state,
                    stats: store.settings.showStats ? sender.stats : nil
                )
                Spacer()
                HStack(spacing: 10) {
                    CircleButton(systemImage: store.settings.showSelfView ? "person.crop.square.fill" : "person.crop.square") {
                        store.settings.showSelfView.toggle()
                    }
                    CircleButton(systemImage: "gearshape.fill") {
                        showSettings = true
                    }
                }
            }
            if let error = sender.cameraError {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .padding(8)
                        .background(.orange.opacity(0.85), in: Capsule())
                    Spacer()
                }
            }
            Spacer()
        }
        .padding(20)
    }
}

private struct FeedPill: View {
    let title: String
    let systemImage: String
    let state: FeedState
    let stats: LinkStats?

    private var color: Color {
        switch state {
        case .live: return .green
        case .off: return .gray
        case .failed: return .red
        default: return .yellow
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 10, height: 10)
                Text(title).font(.caption.weight(.bold))
                Text(state.label).font(.caption).lineLimit(1)
            }
            if let stats, state.isLive {
                Text(stats.summary)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct CircleButton: View {
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title2)
                .frame(width: 48, height: 48)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
    }
}
