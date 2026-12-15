import SwiftUI

struct StatusBanner: View {
    let phase: PipelinePhase
    let title: String
    let progress: Double

    var body: some View {
        HStack(spacing: 10) {
            statusIcon
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(foreground)
                    .fixedSize(horizontal: false, vertical: true)
                if phase == .encoding || phase == .applying {
                    ProgressView(value: min(max(progress, 0), 1))
                        .progressViewStyle(.linear)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch phase {
        case .encoding, .inspecting, .applying, .restoring:
            ProgressView()
                .controlSize(.small)
        case .applied, .restored, .needsManualSelect:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .failed, .missingCatalog:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        case .idle:
            Image(systemName: "sparkles")
                .foregroundStyle(.secondary)
        }
    }

    private var foreground: Color {
        switch phase {
        case .failed:
            return .red
        case .applied, .restored:
            return .primary
        default:
            return .primary
        }
    }

    private var background: Color {
        switch phase {
        case .failed:
            return Color.red.opacity(0.08)
        case .applied, .restored, .needsManualSelect:
            return Color.green.opacity(0.08)
        case .missingCatalog:
            return Color.orange.opacity(0.08)
        default:
            return Color.primary.opacity(0.04)
        }
    }
}
