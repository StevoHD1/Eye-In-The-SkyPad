import AVFoundation
import HaishinKit
import SRTHaishinKit
import SwiftUI

/// Captures the iPad camera (front by default) and publishes it as an SRT return feed.
@MainActor
final class ReturnFeedSender: ObservableObject {
    @Published private(set) var state: FeedState = .off
    @Published private(set) var stats = LinkStats()
    @Published private(set) var cameraError: String?
    @Published private(set) var cameras: [CameraOption] = []

    struct CameraOption: Identifiable, Hashable {
        let id: String
        let name: String
    }

    private let mixer = MediaMixer()
    private var connection: SRTConnection?
    private var stream: SRTStream?
    private var runTask: Task<Void, Never>?
    private var captureTask: Task<Void, Never>?
    private var appliedCamera: CameraSettings?
    private var appliedIncludeAudio: Bool?
    private var appliedConnection: ReturnFeedSettings?
    private var isCaptureRunning = false

    init() {
        refreshCameras()
    }

    // MARK: - Public API

    /// Applies settings. Camera changes are applied live; connection/encoder changes restart the link.
    func apply(_ settings: ReturnFeedSettings) {
        let cameraChanged = appliedCamera != settings.camera || appliedIncludeAudio != settings.encoder.includeAudio
        if cameraChanged {
            appliedCamera = settings.camera
            appliedIncludeAudio = settings.encoder.includeAudio
            let previous = captureTask
            captureTask = Task { [weak self] in
                await previous?.value
                await self?.configureCapture(settings.camera, includeAudio: settings.encoder.includeAudio)
            }
        }

        // Only restart the SRT link when something other than live camera controls changed.
        // Resolution and frame rate change the encoder input, so they do restart it.
        var connectionKey = settings
        connectionKey.camera = CameraSettings(
            resolution: settings.camera.resolution,
            frameRate: settings.camera.frameRate
        )
        guard connectionKey != appliedConnection else { return }
        appliedConnection = connectionKey
        restartLink(settings)
    }

    func stop() {
        runTask?.cancel()
        runTask = nil
        Task { await teardownLink() }
        state = .off
    }

    /// Call when the interface rotates so the return feed stays upright.
    func updateOrientation(_ orientation: UIInterfaceOrientation) {
        let videoOrientation: AVCaptureVideoOrientation
        switch orientation {
        case .landscapeLeft: videoOrientation = .landscapeLeft
        case .portrait: videoOrientation = .portrait
        case .portraitUpsideDown: videoOrientation = .portraitUpsideDown
        default: videoOrientation = .landscapeRight
        }
        Task { await mixer.setVideoOrientation(videoOrientation) }
    }

    func refreshCameras() {
        let types: [AVCaptureDevice.DeviceType] = [
            .builtInWideAngleCamera, .builtInUltraWideCamera, .builtInTelephotoCamera, .external
        ]
        let devices = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified).devices
        cameras = devices.map { device in
            let position: String
            switch device.position {
            case .front: position = "Front"
            case .back: position = "Back"
            default: position = "External"
            }
            return CameraOption(id: device.uniqueID, name: "\(position) – \(device.localizedName)")
        }
    }

    // MARK: - Capture

    private static func device(for camera: CameraSettings) -> AVCaptureDevice? {
        if !camera.deviceID.isEmpty, let device = AVCaptureDevice(uniqueID: camera.deviceID) {
            return device
        }
        return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
            ?? AVCaptureDevice.default(for: .video)
    }

    private func configureCapture(_ camera: CameraSettings, includeAudio: Bool) async {
        guard await requestAccess(includeAudio: includeAudio) else { return }
        cameraError = nil

        await mixer.configuration { session in
            session.automaticallyConfiguresApplicationAudioSession = false
        }
        AudioSessionManager.shared.activate()

        // Center Stage is an app-wide camera setting on iPad.
        AVCaptureDevice.centerStageControlMode = .cooperative
        AVCaptureDevice.isCenterStageEnabled = camera.centerStage

        guard let device = Self.device(for: camera) else {
            cameraError = "No camera available"
            return
        }

        await mixer.setSessionPreset(camera.resolution.preset)
        do {
            let mirror = camera.mirrorOutput
            let stabilization = camera.stabilization.mode
            try await mixer.attachVideo(device) { unit in
                unit.isVideoMirrored = mirror
                unit.preferredVideoStabilizationMode = stabilization
            }
        } catch {
            cameraError = "Camera: \(error.localizedDescription)"
        }
        do {
            try await mixer.setFrameRate(camera.frameRate)
        } catch {
            cameraError = "\(Int(camera.frameRate)) fps isn't supported at \(camera.resolution.label) on this camera"
        }
        do {
            try await mixer.attachAudio(includeAudio ? AVCaptureDevice.default(for: .audio) : nil)
        } catch {
            cameraError = "Microphone: \(error.localizedDescription)"
        }

        applyLiveControls(camera, device: device)

        if !isCaptureRunning {
            await mixer.startRunning()
            isCaptureRunning = true
        }
        if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
            updateOrientation(scene.effectiveGeometry.interfaceOrientation)
        }
    }

    private func applyLiveControls(_ camera: CameraSettings, device: AVCaptureDevice) {
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            let maxZoom = min(device.maxAvailableVideoZoomFactor, 10)
            device.videoZoomFactor = max(device.minAvailableVideoZoomFactor, min(CGFloat(camera.zoom), maxZoom))
            let bias = max(device.minExposureTargetBias, min(Float(camera.exposureBias), device.maxExposureTargetBias))
            device.setExposureTargetBias(bias)
            if device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposureMode = .continuousAutoExposure
            }
            if device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusMode = .continuousAutoFocus
            }
        } catch {
            cameraError = "Camera controls: \(error.localizedDescription)"
        }
    }

    private func requestAccess(includeAudio: Bool) async -> Bool {
        let video = await AVCaptureDevice.requestAccess(for: .video)
        if !video {
            cameraError = "Camera access denied – enable it in Settings › SkyPad"
            return false
        }
        if includeAudio, !(await AVCaptureDevice.requestAccess(for: .audio)) {
            cameraError = "Microphone access denied – return feed will be video only"
        }
        return true
    }

    // MARK: - SRT link

    private func restartLink(_ settings: ReturnFeedSettings) {
        let previous = runTask
        previous?.cancel()
        runTask = Task { [weak self] in
            await self?.teardownLink()
            await previous?.value
            guard let self, !Task.isCancelled else { return }
            guard settings.enabled else {
                self.state = .off
                return
            }
            guard settings.endpoint.isReady else {
                self.state = .failed("Return feed not configured")
                return
            }
            // Make sure the camera is set up before we publish.
            await self.captureTask?.value
            await self.run(settings)
        }
    }

    private func run(_ settings: ReturnFeedSettings) async {
        let endpoint = settings.endpoint
        let encoder = settings.encoder
        while !Task.isCancelled {
            let connection = SRTConnection()
            let stream = SRTStream(connection: connection)
            self.connection = connection
            self.stream = stream

            do {
                let video = VideoCodecSettings(
                    videoSize: settings.camera.resolution.size,
                    bitRate: encoder.videoBitrateKbps * 1000,
                    profileLevel: encoder.codec.profileLevel,
                    maxKeyFrameIntervalDuration: Int32(encoder.keyframeIntervalSeconds),
                    allowFrameReordering: false,
                    isLowLatencyRateControlEnabled: encoder.lowLatencyRateControl,
                    expectedFrameRate: settings.camera.frameRate
                )
                try await stream.setVideoSettings(video)
                if encoder.includeAudio {
                    try await stream.setAudioSettings(AudioCodecSettings(bitRate: encoder.audioBitrateKbps * 1000))
                }
                await stream.setExpectedMedias(encoder.includeAudio ? [.video, .audio] : [.video])
                try await connection.applyStringOptions(endpoint)

                state = endpoint.mode == .listener ? .listening(endpoint.port) : .connecting(endpoint.summary)
                try await connection.connect(endpoint.makeURL())
                guard !Task.isCancelled else { break }
                await mixer.addOutput(stream)
                await stream.publish()
                state = .live

                while !Task.isCancelled, await connection.connected {
                    if let data = await connection.performanceData {
                        stats = LinkStats(data, sending: true)
                    }
                    try? await Task.sleep(for: .seconds(1))
                }
                guard !Task.isCancelled else { break }
                state = .retrying("link lost")
            } catch {
                guard !Task.isCancelled else { break }
                state = endpoint.autoReconnect
                    ? .retrying(SRTErrorText.describe(error))
                    : .failed(SRTErrorText.describe(error))
            }

            await teardownLink()
            stats = LinkStats()
            guard endpoint.autoReconnect else { return }
            try? await Task.sleep(for: .seconds(2))
        }
        await teardownLink()
    }

    private func teardownLink() async {
        guard let connection, let stream else { return }
        self.connection = nil
        self.stream = nil
        await mixer.removeOutput(stream)
        await stream.close()
        await connection.close()
    }

    fileprivate func attachPreview(_ view: MTHKView) async {
        await mixer.addOutput(view)
    }
}

extension ReturnFeedSender: MTHKViewRepresentable.PreviewSource {
    nonisolated func connect(to view: MTHKView) {
        Task { @MainActor in
            await self.attachPreview(view)
        }
    }
}
