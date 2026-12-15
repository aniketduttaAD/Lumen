import Foundation

enum VideoLockIDs {
    static let categoryID = "56494445-4F4C-4F43-4B00-000000000001"
    static let subcategoryID = "56494445-4F4C-4F43-4B00-000000000002"
    /// Official Aerial ID. WallpaperAerialsExtension reliably plays this slot;
    /// unknown UUIDs often sit on the preview still. We overwrite the local
    /// movie and pin it immutable so CDN sync cannot replace it mid-session.
    static let assetID = "4207734D-74FE-4F92-B5E1-6EC8DEE24A15"
    static let appleGoldenGateAssetID = assetID
    /// Previous Lumen-only catalog entries to scrub.
    static let legacyAssetIDs = [
        "56494445-4F4C-4F43-4B00-0000000000AA"
    ]

    static let categoryName = "Lumen"
    static let categoryDescription = "Lumen video wallpaper"
    static let shotID = "LUMEN"

    static let landscapesCategoryID = "A33A55D9-EDEA-4596-A850-6C10B54FBBB5"
    static let landscapesSubcategoryID = "67512508-D33E-4CBC-8A9E-BE55CEE35C4C"

    static let systemEntriesURL = URL(
        fileURLWithPath: "/System/Library/ExtensionKit/Extensions/WallpaperAerialsExtension.appex/Contents/Resources/entries.json"
    )
}
