// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Compression

/// Pure Swift ZIP archive writer/reader supporting STORE (method 0) and DEFLATE (method 8),
/// matching `org.isoron.platform.io.ZipWriter`.
public final class ZipWriter {
    private struct Entry {
        let name: String
        let data: Data
        let crc32: UInt32
        let compressed: Data
        let method: UInt16
    }

    private var entries: [Entry] = []
    private var currentDate: Date

    public init(date: Date = Date()) {
        self.currentDate = date
    }

    public func addEntry(_ name: String, _ content: Data) {
        let crc = CRC32.compute(content)
        // Decide whether deflate actually shrinks data
        if let deflated = ZipDeflate.deflate(content), deflated.count < content.count {
            entries.append(Entry(name: name, data: content, crc32: crc, compressed: deflated, method: 8))
        } else {
            entries.append(Entry(name: name, data: content, crc32: crc, compressed: content, method: 0))
        }
    }

    public func addEntry(_ name: String, _ text: String) {
        addEntry(name, Data(text.utf8))
    }

    public func toBytes() -> Data {
        var out = Data()
        var central = Data()
        let (dosTime, dosDate) = ZipWriter.dosDateTime(from: currentDate)

        for entry in entries {
            let nameBytes = Data(entry.name.utf8)
            let localOffset = UInt32(out.count)

            // Local file header signature 0x04034b50
            out.appendLE(UInt32(0x04034b50))
            out.appendLE(UInt16(20)) // version needed
            out.appendLE(UInt16(0x0800)) // UTF-8 flag
            out.appendLE(entry.method)
            out.appendLE(dosTime)
            out.appendLE(dosDate)
            out.appendLE(entry.crc32)
            out.appendLE(UInt32(entry.compressed.count))
            out.appendLE(UInt32(entry.data.count))
            out.appendLE(UInt16(nameBytes.count))
            out.appendLE(UInt16(0))
            out.append(nameBytes)
            out.append(entry.compressed)

            // Central directory header signature 0x02014b50
            central.appendLE(UInt32(0x02014b50))
            central.appendLE(UInt16(20)) // version made by
            central.appendLE(UInt16(20)) // version needed
            central.appendLE(UInt16(0x0800))
            central.appendLE(entry.method)
            central.appendLE(dosTime)
            central.appendLE(dosDate)
            central.appendLE(entry.crc32)
            central.appendLE(UInt32(entry.compressed.count))
            central.appendLE(UInt32(entry.data.count))
            central.appendLE(UInt16(nameBytes.count))
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0))
            central.appendLE(UInt32(0))
            central.appendLE(localOffset)
            central.append(nameBytes)
        }

        let centralOffset = UInt32(out.count)
        out.append(central)
        let centralSize = UInt32(central.count)

        // End of central directory record signature 0x06054b50
        out.appendLE(UInt32(0x06054b50))
        out.appendLE(UInt16(0))
        out.appendLE(UInt16(0))
        out.appendLE(UInt16(entries.count))
        out.appendLE(UInt16(entries.count))
        out.appendLE(centralSize)
        out.appendLE(centralOffset)
        out.appendLE(UInt16(0))

        return out
    }

    private static func dosDateTime(from date: Date) -> (UInt16, UInt16) {
        let cal = Calendar(identifier: .gregorian)
        let comps = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = max(1980, comps.year ?? 2025) - 1980
        let month = max(1, comps.month ?? 1)
        let day = max(1, comps.day ?? 1)
        let hour = comps.hour ?? 0
        let minute = comps.minute ?? 0
        let second = (comps.second ?? 0) / 2
        let dosTime = UInt16((hour << 11) | (minute << 5) | second)
        let dosDate = UInt16((year << 9) | (month << 5) | day)
        return (dosTime, dosDate)
    }
}

public enum ZipReader {
    public static func extractAll(_ data: Data) -> [String: Data] {
        var result: [String: Data] = [:]
        guard data.count >= 22 else { return result }

        // Locate EOCD signature from end
        let bytes = [UInt8](data)
        var eocdIndex = -1
        let minIndex = max(0, bytes.count - 65557)
        var i = bytes.count - 22
        while i >= minIndex {
            if bytes[i] == 0x50 && bytes[i + 1] == 0x4b && bytes[i + 2] == 0x05 && bytes[i + 3] == 0x06 {
                eocdIndex = i
                break
            }
            i -= 1
        }
        guard eocdIndex >= 0, eocdIndex + 22 <= bytes.count else { return result }

        let entryCount = Int(readUInt16(bytes, eocdIndex + 10))
        var offset = Int(readUInt32(bytes, eocdIndex + 16))

        for _ in 0..<entryCount {
            guard offset + 46 <= bytes.count else { break }
            let sig = readUInt32(bytes, offset)
            guard sig == 0x02014b50 else { break }
            let method = readUInt16(bytes, offset + 10)
            let compSize = Int(readUInt32(bytes, offset + 20))
            let nameLen = Int(readUInt16(bytes, offset + 28))
            let extraLen = Int(readUInt16(bytes, offset + 30))
            let commentLen = Int(readUInt16(bytes, offset + 32))
            let localOffset = Int(readUInt32(bytes, offset + 42))
            guard offset + 46 + nameLen <= bytes.count else { break }
            let nameData = data.subdata(in: (offset + 46)..<(offset + 46 + nameLen))
            let name = String(data: nameData, encoding: .utf8) ?? ""

            // Read local header to locate data
            if localOffset + 30 <= bytes.count && readUInt32(bytes, localOffset) == 0x04034b50 {
                let localNameLen = Int(readUInt16(bytes, localOffset + 26))
                let localExtraLen = Int(readUInt16(bytes, localOffset + 28))
                let dataStart = localOffset + 30 + localNameLen + localExtraLen
                if dataStart + compSize <= data.count {
                    let compData = data.subdata(in: dataStart..<(dataStart + compSize))
                    if method == 0 {
                        result[name] = compData
                    } else if method == 8, let inflated = ZipDeflate.inflate(compData, expectedSize: 1_048_576) {
                        result[name] = inflated
                    }
                }
            }

            offset += 46 + nameLen + extraLen + commentLen
        }
        return result
    }

    private static func readUInt16(_ b: [UInt8], _ idx: Int) -> UInt16 {
        UInt16(b[idx]) | (UInt16(b[idx + 1]) << 8)
    }

    private static func readUInt32(_ b: [UInt8], _ idx: Int) -> UInt32 {
        UInt32(b[idx]) | (UInt32(b[idx + 1]) << 8) | (UInt32(b[idx + 2]) << 16) | (UInt32(b[idx + 3]) << 24)
    }
}

private enum CRC32 {
    private static let table: [UInt32] = {
        var t = [UInt32](repeating: 0, count: 256)
        for i in 0..<256 {
            var c = UInt32(i)
            for _ in 0..<8 {
                if (c & 1) != 0 {
                    c = 0xEDB88320 ^ (c >> 1)
                } else {
                    c = c >> 1
                }
            }
            t[i] = c
        }
        return t
    }()

    static func compute(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFFFFFF
        for byte in data {
            c = table[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8)
        }
        return c ^ 0xFFFFFFFF
    }
}

private enum ZipDeflate {
    static func deflate(_ data: Data) -> Data? {
        guard !data.isEmpty else { return Data() }
        let dstCapacity = max(data.count + 64, 256)
        var dst = [UInt8](repeating: 0, count: dstCapacity)
        let size = data.withUnsafeBytes { rawBuf -> Int in
            guard let srcPtr = rawBuf.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_encode_buffer(
                &dst,
                dstCapacity,
                srcPtr,
                data.count,
                nil,
                COMPRESSION_ZLIB
            )
        }
        guard size > 0 else { return nil }
        return Data(dst.prefix(size))
    }

    static func inflate(_ data: Data, expectedSize: Int) -> Data? {
        guard !data.isEmpty else { return Data() }
        let capacity = max(expectedSize, data.count * 4)
        var dst = [UInt8](repeating: 0, count: capacity)
        let size = data.withUnsafeBytes { rawBuf -> Int in
            guard let srcPtr = rawBuf.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_decode_buffer(
                &dst,
                capacity,
                srcPtr,
                data.count,
                nil,
                COMPRESSION_ZLIB
            )
        }
        guard size > 0 else { return nil }
        return Data(dst.prefix(size))
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        var v = value.littleEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }

    mutating func appendLE(_ value: UInt32) {
        var v = value.littleEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }
}
