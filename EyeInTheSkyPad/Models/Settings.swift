import AVFoundation
import Foundation
import VideoToolbox

// MARK: - SRT

enum SRTConnectionMode: String, Codable, CaseIterable, Identifiable {
    case caller
    case listener
    case rendezvous

    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum SRTKeyLength: Int, Codable, CaseIterable, Identifiable {
    case auto = 0
    case aes128 = 16
    case aes192 = 24
    case aes256 = 32

    var id: Int { rawValue }
    var label: String {
        switch self {
        case .auto: return "Auto"
        case .aes128: return "AES-128"
        case .aes192: return "AES-192"
        case .aes256: return "AES-256"
        }
    }
}

/// Connection settings shared by the multiview (receive) and return (send) feeds.
struct SRTEndpointSettings: Codable, Equatable {
    var mode: SRTConnectionMode = .caller
    /// Remote host for caller/rendezvous. Ignored in listener mode.
    var host: String = ""
    /// Remote port for caller, local port for listener, both for rendezvous.
    var port: Int = 9000
    /// SRT latency in milliseconds (SRTO_LATENCY).
    var latencyMs: Int = 120
    /// Connect timeout in milliseconds (SRTO_CONNTIMEO).
    var connectTimeoutMs: Int = 3000
    /// AES passphrase (10–79 characters). Empty disables encryption.
    var passphrase: String = ""
    var keyLength: SRTKeyLength = .auto
    /// SRTO_STREAMID, e.g. `#!::r=live/multiview,m=request`.
    var streamID: String = ""
    var autoReconnect: Bool = true

    var isPassphraseValid: Bool {
        passphrase.isEmpty || (10...79).contains(passphrase.count)
    }

    var isReady: Bool {
        guard (1...65535).contains(port), isPassphraseValid else { return false }
        return mode == .listener || !host.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Builds the URL understood by `SRTConnection.connect(_:)`.
    /// String options (passphrase, stream ID) are applied separately as socket options
    /// so special characters don't have to survive URL parsing.
    func makeURL() -> URL? {
        var components = URLComponents()
        components.scheme = "srt"
        switch mode {
        case .listener:
            components.host = "0.0.0.0"
        case .caller, .rendezvous:
            components.host = host.trimmingCharacters(in: .whitespaces)
        }
        components.port = port
        var query = [
            URLQueryItem(name: "mode", value: mode.rawValue),
            URLQueryItem(name: "latency", value: String(latencyMs)),
            URLQueryItem(name: "conntimeo", value: String(connectTimeoutMs))
        ]
        if !passphrase.isEmpty, keyLength != .auto {
            query.append(URLQueryItem(name: "pbkeylen", value: String(keyLength.rawValue)))
        }
        components.queryItems = query
        return components.url
    }

    var summary: String {
        switch mode {
        case .listener: return "listen :\(port)"
        case .caller: return "\(host):\(port)"
        case .rendezvous: return "rdv \(host):\(port)"
        }
    }
}

// MARK: - Multiview (receive)

enum VideoFit: String, Codable, CaseIterable, Identifiable {
    case fit, fill, stretch
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var gravity: AVLayerVideoGravity {
        switch self {
        case .fit: return .resizeAspect
        case .fill: return .resizeAspectFill
        case .stretch: return .resize
        }
    }
}

struct MultiviewSettings: Codable, Equatable {
    var enabled: Bool = true
    var endpoint = SRTEndpointSettings(mode: .caller, port: 9000)
    /// Local de-jitter buffer applied by the player, in milliseconds (0–1000).
    var playbackBufferMs: Int = 0
    var fit: VideoFit = .fit
    var playAudio: Bool = false
}

// MARK: - Return feed (send)

enum VideoCodecChoice: String, Codable, CaseIterable, Identifiable {
    case h264, hevc
    var id: String { rawValue }
    var label: String { self == .h264 ? "H.264" : "HEVC (H.265)" }
    var profileLevel: String {
        switch self {
        case .h264: return kVTProfileLevel_H264_High_AutoLevel as String
        case .hevc: return kVTProfileLevel_HEVC_Main_AutoLevel as String
        }
    }
}

enum ResolutionChoice: String, Codable, CaseIterable, Identifiable {
    case p540, p720, p1080, p2160
    var id: String { rawValue }
    var label: String {
        switch self {
        case .p540: return "960×540"
        case .p720: return "1280×720"
        case .p1080: return "1920×1080"
        case .p2160: return "3840×2160"
        }
    }
    var size: CGSize {
        switch self {
        case .p540: return CGSize(width: 960, height: 540)
        case .p720: return CGSize(width: 1280, height: 720)
        case .p1080: return CGSize(width: 1920, height: 1080)
        case .p2160: return CGSize(width: 3840, height: 2160)
        }
    }
    var preset: AVCaptureSession.Preset {
        switch self {
        case .p540: return .iFrame960x540
        case .p720: return .hd1280x720
        case .p1080: return .hd1920x1080
        case .p2160: return .hd4K3840x2160
        }
    }
}

enum StabilizationChoice: String, Codable, CaseIterable, Identifiable {
    case off, standard, cinematic, auto
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var mode: AVCaptureVideoStabilizationMode {
        switch self {
        case .off: return .off
        case .standard: return .standard
        case .cinematic: return .cinematic
        case .auto: return .auto
        }
    }
}

struct CameraSettings: Codable, Equatable {
    /// `AVCaptureDevice.uniqueID`; empty means "front wide-angle".
    var deviceID: String = ""
    var resolution: ResolutionChoice = .p1080
    var frameRate: Double = 30
    var mirrorOutput: Bool = false
    var mirrorSelfView: Bool = true
    var stabilization: StabilizationChoice = .off
    var centerStage: Bool = false
    var zoom: Double = 1.0
    /// Exposure compensation in EV.
    var exposureBias: Double = 0
}

struct EncoderSettings: Codable, Equatable {
    var codec: VideoCodecChoice = .h264
    var videoBitrateKbps: Int = 6000
    var keyframeIntervalSeconds: Int = 1
    var lowLatencyRateControl: Bool = true
    var includeAudio: Bool = true
    var audioBitrateKbps: Int = 128
}

struct ReturnFeedSettings: Codable, Equatable {
    var enabled: Bool = true
    var endpoint = SRTEndpointSettings(mode: .caller, port: 9001)
    var camera = CameraSettings()
    var encoder = EncoderSettings()
}

// MARK: - App

struct AppSettings: Codable, Equatable {
    var multiview = MultiviewSettings()
    var returnFeed = ReturnFeedSettings()
    var showSelfView: Bool = true
    var showStats: Bool = true
}

@MainActor
final class SettingsStore: ObservableObject {
    private static let key = "EyeInTheSkyPad.settings.v1"

    @Published var settings: AppSettings {
        didSet { save() }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
        } else {
            settings = AppSettings()
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}
