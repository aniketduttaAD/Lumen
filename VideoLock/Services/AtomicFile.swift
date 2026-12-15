import Darwin
import Foundation

enum AtomicFile {
    static func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        stripProtectionAttributes(at: url)
        stripProtectionAttributes(at: url.deletingLastPathComponent())

        if FileManager.default.fileExists(atPath: url.path) {
            do {
                try overwriteExisting(data, at: url)
            } catch {
                try exchangeInSameDirectory(data, at: url)
            }
        } else {
            try data.write(to: url)
        }

        stripProtectionAttributes(at: url)
        try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
    }

    static func copy(from source: URL, to destination: URL) throws {
        let data = try Data(contentsOf: source)
        try write(data, to: destination)
    }

    static func stripProtectionAttributes(at url: URL) {
        let names = [
            "com.apple.quarantine",
            "com.apple.provenance",
            "com.apple.macl"
        ]
        for name in names {
            removexattr(url.path, name, 0)
            removexattr(url.path, name, XATTR_NOFOLLOW)
        }
    }

    private static func overwriteExisting(_ data: Data, at url: URL) throws {
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.truncate(atOffset: 0)
        try handle.write(contentsOf: data)
        try handle.synchronize()
    }

    private static func exchangeInSameDirectory(_ data: Data, at url: URL) throws {
        let sibling = url.deletingLastPathComponent()
            .appendingPathComponent(".\(url.lastPathComponent).videolock")
        try? FileManager.default.removeItem(at: sibling)
        try data.write(to: sibling)
        let status = sibling.path.withCString { src in
            url.path.withCString { dst in
                rename(src, dst)
            }
        }
        if status != 0 {
            try? FileManager.default.removeItem(at: sibling)
            throw NSError(
                domain: NSPOSIXErrorDomain,
                code: Int(errno),
                userInfo: [NSLocalizedDescriptionKey: "Could not replace \(url.lastPathComponent)."]
            )
        }
    }
}
