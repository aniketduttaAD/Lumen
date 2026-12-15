import Foundation

enum TemporalGroupDetector {
    static func hasTemporalScalability(at url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return false
        }
        defer { try? handle.close() }

        var foundTSCL = false
        var foundTSAS = false
        let overlap = 16
        let chunkSize = 8 * 1024 * 1024
        var carry = Data()

        while true {
            let chunk: Data
            do {
                chunk = try handle.read(upToCount: chunkSize) ?? Data()
            } catch {
                break
            }
            if chunk.isEmpty {
                break
            }

            let buffer = carry + chunk
            scan(buffer, foundTSCL: &foundTSCL, foundTSAS: &foundTSAS)
            if foundTSCL && foundTSAS {
                return true
            }
            carry = Data(buffer.suffix(overlap))
        }

        return foundTSCL && foundTSAS
    }

    private static func scan(_ data: Data, foundTSCL: inout Bool, foundTSAS: inout Bool) {
        let bytes = [UInt8](data)
        guard bytes.count >= 12 else { return }

        var index = 0
        while index <= bytes.count - 12 {
            if bytes[index] == 0x73,
               bytes[index + 1] == 0x67,
               bytes[index + 2] == 0x70,
               bytes[index + 3] == 0x64 {
                let groupingType = String(
                    bytes: bytes[(index + 8)..<(index + 12)],
                    encoding: .ascii
                )
                if groupingType == "tscl" {
                    foundTSCL = true
                } else if groupingType == "tsas" {
                    foundTSAS = true
                }
                index += 4
            } else {
                index += 1
            }
        }
    }
}
