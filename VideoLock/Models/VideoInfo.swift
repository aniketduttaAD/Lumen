import Foundation

struct VideoInfo: Equatable, Sendable {
    let url: URL
    let displayName: String
    let width: Int
    let height: Int
    let frameRate: Double
    let duration: TimeInterval
    let codecName: String
    let hasTemporalScalability: Bool

    var resolutionLabel: String {
        "\(width) × \(height)"
    }

    var durationLabel: String {
        if duration < 60 {
            return String(format: "%.0fs", duration)
        }
        let minutes = Int(duration) / 60
        let seconds = Int(duration) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    var frameRateLabel: String {
        if frameRate.rounded() == frameRate {
            return "\(Int(frameRate)) fps"
        }
        return String(format: "%.2f fps", frameRate)
    }

    var summary: String {
        "\(resolutionLabel)  ·  \(frameRateLabel)  ·  \(durationLabel)  ·  \(codecName)"
    }
}

enum PipelinePhase: Equatable {
    case idle
    case inspecting
    case encoding
    case applying
    case applied
    case needsManualSelect
    case restoring
    case restored
    case missingCatalog
    case failed(String)

    var isBusy: Bool {
        switch self {
        case .inspecting, .encoding, .applying, .restoring:
            return true
        default:
            return false
        }
    }
}
