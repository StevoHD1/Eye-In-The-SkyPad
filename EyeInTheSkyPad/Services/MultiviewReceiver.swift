import AVFoundation
import HaishinKit
import SRTHaishinKit
import SwiftUI

/// Receives the upstream multiview over SRT and renders it into an `MTHKView`.
@MainActor
final class MultiviewReceiver: ObservableObject {
    @Published private(set) var state: FeedState = .off
    @Published private(set) var stats = LinkStats()

    private var view: MTHKView?
    private var connection: SRTConnection?
    private var stream: SRTStream?
    private var runTask: Task<Void, Never>?
    private let audioPlayer = AudioPlayer(audioEngine: AVAudioEngine())

    /// Restarts the receiver with new settings (or stops it if disabled).
    func apply(_ settings: MultiviewSettings) {
        let previous = runTask
        previous?.cancel()
        runTask = Task { [weak self] in
            await self?.teardown()
            await previous?.value
            guard let self, !Task.isCancelled else { return }
            guard settings.enabled else {
                self.state = .off
                return
            }
            guard settings.endpoint.isReady else {
                self.state = .failed("Multiview not configured")
                return
            }
            await self.run(settings)
        }
    }

    func stop() {
        runTask?.cancel()
        runTask = nil
        Task { await teardown() }
        state = .off
    }

    // MARK: - Private

    private func run(_ settings: MultiviewSettings) async {
        let endpoint = settings.endpoint
        while !Task.isCancelled {
            let connection = SRTConnection()
            let stream = SRTStream(connection: connection)
            self.connection = connection
            self.stream = stream

            do {
                try await stream.setBufferTime(Double(settings.playbackBufferMs) / 1000)
                await stream.attachAudioPlayer(settings.playAudio ? audioPlayer : nil)
                if let view {
                    await stream.addOutput(view)
                }
                try await connection.applyStringOptions(endpoint)

                state = endpoint.mode == .listener ? .listening(endpoint.port) : .connecting(endpoint.summary)
                try await connection.connect(endpoint.makeURL())
                guard !Task.isCancelled else { break }
                await stream.play()
                state = .live

                // Monitor until the link drops or we are cancelled.
                while !Task.isCancelled, await connection.connected {
                    if let data = await connection.performanceData {
                        stats = LinkStats(data, sending: false)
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

            await teardown()
            stats = LinkStats()
            guard endpoint.autoReconnect else { return }
            try? await Task.sleep(for: .seconds(2))
        }
        await teardown()
    }

    private func teardown() async {
        guard let connection, let stream else { return }
        self.connection = nil
        self.stream = nil
        if let view {
            await stream.removeOutput(view)
        }
        await stream.attachAudioPlayer(nil)
        await stream.close()
        await connection.close()
    }

    fileprivate func attach(_ view: MTHKView) {
        self.view = view
        guard let stream else { return }
        Task { await stream.addOutput(view) }
    }
}

extension MultiviewReceiver: MTHKViewRepresentable.PreviewSource {
    nonisolated func connect(to view: MTHKView) {
        Task { @MainActor in
            self.attach(view)
        }
    }
}
