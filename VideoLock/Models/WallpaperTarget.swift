import Foundation

struct WallpaperTarget: Equatable, Sendable {
    var desktop: Bool
    var lockScreen: Bool

    /// Lumen always applies to both places.
    static let both = WallpaperTarget(desktop: true, lockScreen: true)

    var isValid: Bool { desktop && lockScreen }

    var buttonTitle: String { "Set as Wallpaper" }

    var successTitle: String {
        "Playing on Desktop and Lock Screen"
    }

    var readyTitle: String {
        "Ready to set your video on Desktop and Lock Screen"
    }

    var summary: String { "Desktop and Lock Screen" }
}
