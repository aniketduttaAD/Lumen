import SwiftUI

struct DropZoneView: View {
    var isTargeted: Bool
    var onChoose: () -> Void

    var body: some View {
        Button(action: onChoose) {
            VStack(spacing: 14) {
                Image(systemName: "play.rectangle.on.rectangle")
                    .font(.system(size: 38, weight: .medium))
                    .foregroundStyle(.primary)
                    .accessibilityHidden(true)
                VStack(spacing: 4) {
                    Text("Add a video")
                        .font(.title3.weight(.semibold))
                    Text("Drop a MOV, MP4, or M4V, then set it as your wallpaper")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                Text("Choose Video")
                    .font(.headline)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 7)
                    .background(.thinMaterial, in: Capsule())
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Choose a video")
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    isTargeted ? Color.accentColor : Color.secondary.opacity(0.28),
                    style: StrokeStyle(lineWidth: isTargeted ? 2 : 1.2, dash: [8, 6])
                )
        }
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(isTargeted ? Color.accentColor.opacity(0.08) : Color.primary.opacity(0.03))
        )
    }
}
