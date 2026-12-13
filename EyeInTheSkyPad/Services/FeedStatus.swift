import Foundation
import SRTHaishinKit

/// High-level state of one SRT feed, shown in the HUD.
enum FeedState: Equatable {
    case off
    case connecting(String)
    case listening(Int)
    case live
    case retrying(String)
    case failed(String)

    var label: String {
        switch self {
        case .off: return "Off"
        case .connecting(let target): return "Connecting \(target)…"
        case .listening(let port): return "Listening on :\(port)…"
        case .live: return "Live"
        case .retrying(let reason): return "Retrying – \(reason)"
        case .failed(let reason): return reason
        }
    }

    var isLive: Bool { self == .live }
}

/// A small snapshot of SRT link statistics.
struct LinkStats: Equatable {
    var rttMs: Double = 0
    var mbps: Double = 0
    var lossPackets: Int = 0
    var retransmits: Int = 0
    var dropped: Int = 0

    init() {}

    init(_ data: SRTPerformanceData, sending: Bool) {
        rttMs = data.msRTT
        mbps = sending ? data.mbpsSendRate : data.mbpsRecvRate
        lossPackets = Int(sending ? data.pktSndLossTotal : data.pktRcvLossTotal)
        retransmits = Int(data.pktRetransTotal)
        dropped = Int(sending ? data.pktSndDropTotal : data.pktRcvDropTotal)
    }

    var summary: String {
        String(format: "%.1f Mb/s · RTT %.0f ms · loss %d · drop %d", mbps, rttMs, lossPackets, dropped)
    }
}

enum SRTErrorText {
    static func describe(_ error: Error) -> String {
        if let error = error as? SRTConnection.Error {
            switch error {
            case .failedToConnect(let reason):
                return "Rejected (\(reason))"
            case .unsupportedUri:
                return "Invalid address"
            case .invalidState:
                return "Connection failed"
            }
        }
        return error.localizedDescription
    }
}

extension SRTConnection {
    /// Applies string options that are awkward to pass through the URL.
    func applyStringOptions(_ endpoint: SRTEndpointSettings) async throws {
        if !endpoint.passphrase.isEmpty {
            try await setSocketOption(SRTSocketOption(name: .passphrase, value: endpoint.passphrase))
        }
        if !endpoint.streamID.isEmpty {
            try await setSocketOption(SRTSocketOption(name: .streamid, value: endpoint.streamID))
        }
    }
}
