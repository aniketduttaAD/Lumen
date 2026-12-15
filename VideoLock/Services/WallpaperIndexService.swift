import Foundation

enum WallpaperIndexService {
    /// Writes Desktop + Lock as the same Aerial (Linked), matching System Settings
    /// when you apply an Aerial to both places. Motion is entirely
    /// WallpaperAerialsExtension — no Lumen overlay decoder.
    static func apply(
        aerialID: String,
        targets: WallpaperTarget,
        indexURL: URL
    ) throws {
        guard FileManager.default.fileExists(atPath: indexURL.path) else {
            throw VideoLockError.indexWriteFailed("Wallpaper Index.plist is missing.")
        }

        let data = try Data(contentsOf: indexURL)
        var format = PropertyListSerialization.PropertyListFormat.binary
        guard var root = try PropertyListSerialization.propertyList(
            from: data,
            options: [.mutableContainersAndLeaves],
            format: &format
        ) as? [String: Any] else {
            throw VideoLockError.indexWriteFailed("Wallpaper Index.plist is not a dictionary.")
        }

        let aerialConfiguration: Data
        do {
            aerialConfiguration = try PropertyListSerialization.data(
                fromPropertyList: ["assetID": aerialID],
                format: .binary,
                options: 0
            )
        } catch {
            throw VideoLockError.indexWriteFailed(error.localizedDescription)
        }

        patchRoot(
            &root,
            aerialConfiguration: aerialConfiguration,
            targets: targets,
            now: Date()
        )
        try write(root, to: indexURL)
    }

    static func usesExpectedWallpaper(
        assetID: String,
        targets: WallpaperTarget,
        indexURL: URL
    ) -> Bool {
        guard let data = try? Data(contentsOf: indexURL) else { return false }
        var format = PropertyListSerialization.PropertyListFormat.binary
        guard let root = try? PropertyListSerialization.propertyList(
            from: data,
            options: [],
            format: &format
        ) as? [String: Any] else {
            return false
        }
        guard let container = primaryContainer(in: root) else { return false }
        guard targets.desktop && targets.lockScreen else { return false }

        if container["Type"] as? String == "linked" {
            return slotIsAerial(container["Linked"], assetID: assetID)
        }

        return slotIsAerial(container["Desktop"], assetID: assetID)
            && slotIsAerial(container["Idle"], assetID: assetID)
    }

    static func restoreOriginal(from backupURL: URL, to indexURL: URL) throws {
        guard FileManager.default.fileExists(atPath: backupURL.path) else {
            throw VideoLockError.backupMissing
        }
        do {
            try AtomicFile.copy(from: backupURL, to: indexURL)
        } catch {
            throw VideoLockError.indexWriteFailed(error.localizedDescription)
        }
    }

    private static func primaryContainer(in root: [String: Any]) -> [String: Any]? {
        if let all = root["AllSpacesAndDisplays"] as? [String: Any] {
            return all
        }
        if let system = root["SystemDefault"] as? [String: Any] {
            return system
        }
        if let displays = root["Displays"] as? [String: Any],
           let first = displays.values.first as? [String: Any] {
            return first
        }
        return nil
    }

    private static func patchRoot(
        _ root: inout [String: Any],
        aerialConfiguration: Data,
        targets: WallpaperTarget,
        now: Date
    ) {
        func patchKey(_ key: String) {
            if var container = root[key] as? [String: Any] {
                patchContainer(
                    &container,
                    aerialConfiguration: aerialConfiguration,
                    targets: targets,
                    now: now
                )
                root[key] = container
            } else if key == "AllSpacesAndDisplays" || key == "SystemDefault" {
                var created: [String: Any] = [:]
                patchContainer(
                    &created,
                    aerialConfiguration: aerialConfiguration,
                    targets: targets,
                    now: now
                )
                root[key] = created
            }
        }

        patchKey("AllSpacesAndDisplays")
        patchKey("SystemDefault")

        if var displays = root["Displays"] as? [String: Any] {
            for key in displays.keys {
                if var screen = displays[key] as? [String: Any] {
                    patchContainer(
                        &screen,
                        aerialConfiguration: aerialConfiguration,
                        targets: targets,
                        now: now
                    )
                    displays[key] = screen
                }
            }
            root["Displays"] = displays
        }

        if var spaces = root["Spaces"] as? [String: Any] {
            for key in spaces.keys {
                if var space = spaces[key] as? [String: Any] {
                    patchSpace(
                        &space,
                        aerialConfiguration: aerialConfiguration,
                        targets: targets,
                        now: now
                    )
                    spaces[key] = space
                }
            }
            root["Spaces"] = spaces
        }
    }

    private static func patchSpace(
        _ space: inout [String: Any],
        aerialConfiguration: Data,
        targets: WallpaperTarget,
        now: Date
    ) {
        if var defaultContainer = space["Default"] as? [String: Any] {
            patchContainer(
                &defaultContainer,
                aerialConfiguration: aerialConfiguration,
                targets: targets,
                now: now
            )
            space["Default"] = defaultContainer
        } else {
            patchContainer(
                &space,
                aerialConfiguration: aerialConfiguration,
                targets: targets,
                now: now
            )
        }

        if var displays = space["Displays"] as? [String: Any] {
            for key in displays.keys {
                if var screen = displays[key] as? [String: Any] {
                    patchContainer(
                        &screen,
                        aerialConfiguration: aerialConfiguration,
                        targets: targets,
                        now: now
                    )
                    displays[key] = screen
                }
            }
            space["Displays"] = displays
        }
    }

    private static func patchContainer(
        _ container: inout [String: Any],
        aerialConfiguration: Data,
        targets: WallpaperTarget,
        now: Date
    ) {
        // Always both → Linked Aerials (one system decoder for Desktop + Lock).
        guard targets.desktop && targets.lockScreen else {
            container["Type"] = "individual"
            container.removeValue(forKey: "Linked")
            return
        }

        var linked = container["Linked"] as? [String: Any] ?? emptySlot()
        applyChoice(
            &linked,
            provider: "com.apple.wallpaper.choice.aerials",
            configuration: aerialConfiguration,
            now: now,
            encodedOptions: aerialEncodedOptions
        )
        container["Type"] = "linked"
        container["Linked"] = linked

        // Keep Desktop/Idle mirrors so older WallpaperAgent builds still resolve.
        var desktop = container["Desktop"] as? [String: Any] ?? emptySlot()
        applyChoice(
            &desktop,
            provider: "com.apple.wallpaper.choice.aerials",
            configuration: aerialConfiguration,
            now: now,
            encodedOptions: aerialEncodedOptions
        )
        container["Desktop"] = desktop

        var idle = container["Idle"] as? [String: Any] ?? emptySlot()
        applyChoice(
            &idle,
            provider: "com.apple.wallpaper.choice.aerials",
            configuration: aerialConfiguration,
            now: now,
            encodedOptions: aerialEncodedOptions
        )
        container["Idle"] = idle
    }

    private static func slotIsAerial(_ slot: Any?, assetID: String) -> Bool {
        guard let slot = slot as? [String: Any] else { return false }
        let choices = ((slot["Content"] as? [String: Any])?["Choices"] as? [[String: Any]]) ?? []
        guard let choice = choices.first else { return false }
        guard choice["Provider"] as? String == "com.apple.wallpaper.choice.aerials" else {
            return false
        }
        guard let configuration = choice["Configuration"] as? Data,
              let decoded = try? PropertyListSerialization.propertyList(
                from: configuration,
                options: [],
                format: nil
              ) as? [String: Any] else {
            return false
        }
        return decoded["assetID"] as? String == assetID
    }

    private static let aerialEncodedOptions: Data = {
        (try? PropertyListSerialization.data(
            fromPropertyList: [
                "values": [
                    "placement": [
                        "picker": ["_0": ["id": "FillScreen"]]
                    ]
                ]
            ],
            format: .binary,
            options: 0
        )) ?? Data()
    }()

    private static func emptySlot() -> [String: Any] {
        [
            "Content": [
                "Choices": [] as [Any]
            ]
        ]
    }

    private static func applyChoice(
        _ slot: inout [String: Any],
        provider: String,
        configuration: Data,
        now: Date,
        encodedOptions: Data
    ) {
        var content = slot["Content"] as? [String: Any] ?? [:]
        content["Choices"] = [[
            "Provider": provider,
            "Files": [] as [Any],
            "Configuration": configuration
        ]]
        content.removeValue(forKey: "Shuffle")
        content["EncodedOptionValues"] = encodedOptions
        slot["Content"] = content
        slot["LastSet"] = now
        slot["LastUse"] = now
    }

    private static func write(_ root: [String: Any], to url: URL) throws {
        let sanitized = stripNulls(root)
        let data: Data
        do {
            data = try PropertyListSerialization.data(fromPropertyList: sanitized, format: .binary, options: 0)
        } catch {
            throw VideoLockError.indexWriteFailed("Could not encode wallpaper settings. \(error.localizedDescription)")
        }
        do {
            try AtomicFile.write(data, to: url)
        } catch {
            throw VideoLockError.indexWriteFailed("Could not save wallpaper settings. \(error.localizedDescription)")
        }
    }

    private static func stripNulls(_ value: Any) -> Any {
        if value is NSNull {
            return [:] as [String: Any]
        }
        if let dictionary = value as? [String: Any] {
            var cleaned: [String: Any] = [:]
            for (key, nested) in dictionary {
                if nested is NSNull {
                    continue
                }
                cleaned[key] = stripNulls(nested)
            }
            return cleaned
        }
        if let array = value as? [Any] {
            return array.compactMap { item -> Any? in
                if item is NSNull { return nil }
                return stripNulls(item)
            }
        }
        return value
    }
}
