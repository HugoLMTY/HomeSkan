import Foundation

// A ZIP archive without compression (method "stored"): several STL files delivered at once with no dependency. Port of
// HomeSku's `room/zip.ts`. Text STL compresses well, but a room weighs a few tens of kB: simplicity wins.

private let crcTable: [UInt32] = (0..<256).map { n in
    var c = UInt32(n)
    for _ in 0..<8 { c = c & 1 != 0 ? 0xedb8_8320 ^ (c >> 1) : c >> 1 }
    return c
}

/// CRC-32 (the one ZIP and PNG use).
public func crc32(_ data: Data) -> UInt32 {
    var crc: UInt32 = 0xffff_ffff
    for byte in data { crc = crcTable[Int((crc ^ UInt32(byte)) & 0xff)] ^ (crc >> 8) }
    return crc ^ 0xffff_ffff
}

/// Time and date in MS-DOS format, the only one ZIP knows. Local time, as JavaScript's `getHours()`, so the same
/// calendar date gives the same bytes. Years before 1980 become 1980; fields wrap to 16 bits like a `Uint16`.
private func dosDateTime(_ date: Date) -> (time: UInt16, day: UInt16) {
    let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
    let time = (c.hour! << 11) | (c.minute! << 5) | (c.second! >> 1)
    let day = ((max(c.year!, 1980) - 1980) << 9) | (c.month! << 5) | c.day!
    return (UInt16(truncatingIfNeeded: time), UInt16(truncatingIfNeeded: day))
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        append(UInt8(value & 0xff))
        append(UInt8(value >> 8))
    }

    mutating func appendLE(_ value: UInt32) {
        for shift in stride(from: 0, to: 32, by: 8) { append(UInt8((value >> UInt32(shift)) & 0xff)) }
    }
}

/// An archive that stores `entries` as they are, in order. The same entries and date always give the same bytes (no
/// "now" is read, file names are UTF-8 and flagged as such).
public func zipStore(_ entries: [ExportFile], date: Date = Date()) -> Data {
    let (time, day) = dosDateTime(date)
    let utf8Flag: UInt16 = 0x0800

    var out = Data()
    out.reserveCapacity(entries.reduce(22) { $0 + $1.data.count + 2 * $1.path.utf8.count + 76 })
    var central = Data()
    for entry in entries {
        let name = Data(entry.path.utf8)
        let crc = crc32(entry.data)
        let size = UInt32(truncatingIfNeeded: entry.data.count)
        let offset = UInt32(truncatingIfNeeded: out.count)

        out.appendLE(UInt32(0x0403_4b50))
        out.appendLE(UInt16(20))
        out.appendLE(utf8Flag)
        out.appendLE(UInt16(0))
        out.appendLE(time)
        out.appendLE(day)
        out.appendLE(crc)
        out.appendLE(size)
        out.appendLE(size)
        out.appendLE(UInt16(truncatingIfNeeded: name.count))
        out.appendLE(UInt16(0))
        out.append(name)
        out.append(entry.data)

        central.appendLE(UInt32(0x0201_4b50))
        central.appendLE(UInt16(20))
        central.appendLE(UInt16(20))
        central.appendLE(utf8Flag)
        central.appendLE(UInt16(0))
        central.appendLE(time)
        central.appendLE(day)
        central.appendLE(crc)
        central.appendLE(size)
        central.appendLE(size)
        central.appendLE(UInt16(truncatingIfNeeded: name.count))
        central.appendLE(UInt16(0))  // extra field length
        central.appendLE(UInt16(0))  // comment length
        central.appendLE(UInt16(0))  // disk number
        central.appendLE(UInt16(0))  // internal attributes
        central.appendLE(UInt32(0))  // external attributes
        central.appendLE(offset)
        central.append(name)
    }

    let directoryOffset = UInt32(truncatingIfNeeded: out.count)
    out.append(central)
    out.appendLE(UInt32(0x0605_4b50))
    out.appendLE(UInt16(0))
    out.appendLE(UInt16(0))
    out.appendLE(UInt16(truncatingIfNeeded: entries.count))
    out.appendLE(UInt16(truncatingIfNeeded: entries.count))
    out.appendLE(UInt32(truncatingIfNeeded: central.count))
    out.appendLE(directoryOffset)
    out.appendLE(UInt16(0))
    return out
}
