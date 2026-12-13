import AVFoundation

/// One shared audio session for both multiview playback and microphone capture.
final class AudioSessionManager {
    static let shared = AudioSessionManager()
    private var isActive = false

    func activate() {
        guard !isActive else { return }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(
                .playAndRecord,
                mode: .videoChat,
                options: [.defaultToSpeaker, .allowBluetoothHFP, .allowBluetoothA2DP]
            )
            try session.setActive(true)
            isActive = true
        } catch {
            print("Audio session error: \(error)")
        }
    }
}
