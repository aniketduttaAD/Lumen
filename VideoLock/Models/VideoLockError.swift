import Foundation

enum VideoLockError: LocalizedError {
    case catalogMissing
    case unsupportedFile
    case noVideoTrack
    case encodeFailed(String)
    case thumbnailFailed
    case catalogWriteFailed(String)
    case indexWriteFailed(String)
    case backupMissing
    case restoreFailed(String)
    case noTargetSelected

    var errorDescription: String? {
        switch self {
        case .catalogMissing:
            return "macOS has not created the Aerial wallpaper catalog yet. Open System Settings → Wallpaper, download any Aerial, then try again."
        case .unsupportedFile:
            return "Choose a .mov, .mp4, or .m4v video."
        case .noVideoTrack:
            return "That file does not contain a video track."
        case .encodeFailed(let message):
            return "Could not prepare the video. \(message)"
        case .thumbnailFailed:
            return "Could not create a wallpaper thumbnail from the video."
        case .catalogWriteFailed(let message):
            return "Could not update the Aerial catalog. Close System Settings and try again. \(message)"
        case .indexWriteFailed(let message):
            return "Could not set the current wallpaper. Close System Settings and try again. \(message)"
        case .backupMissing:
            return "No original wallpaper backup was found. Pick a wallpaper in System Settings if you want to change it."
        case .restoreFailed(let message):
            return "Could not restore the original wallpaper. \(message)"
        case .noTargetSelected:
            return "Choose Desktop, Lock Screen, or both."
        }
    }
}
