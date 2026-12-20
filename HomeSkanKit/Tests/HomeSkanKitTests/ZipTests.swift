import Foundation
import XCTest
@testable import HomeSkanKit

/// A minimal ZIP reader for the tests: central directory, names, data and CRCs.
private func readZip(_ zip: Data) throws -> [(path: String, data: Data, crc: UInt32)] {
    let bytes = [UInt8](zip)
    func u16(_ at: Int) -> Int { Int(bytes[at]) | Int(bytes[at + 1]) << 8 }
    func u32(_ at: Int) -> Int { u16(at) | u16(at + 2) << 16 }
    let end = bytes.count - 22
    XCTAssertEqual(u32(end), 0x0605_4b50, "end of central directory")
    let count = u16(end + 10)
    var at = u32(end + 16)
    var out: [(String, Data, UInt32)] = []
    for _ in 0..<count {
        XCTAssertEqual(u32(at), 0x0201_4b50, "central header")
        XCTAssertEqual(u16(at + 10), 0, "stored, not compressed")
        let crc = UInt32(u32(at + 16))
        let size = u32(at + 24)
        let nameLength = u16(at + 28)
        let local = u32(at + 42)
        let path = String(decoding: bytes[(at + 46)..<(at + 46 + nameLength)], as: UTF8.self)
        XCTAssertEqual(u32(local), 0x0403_4b50, "local header")
        let start = local + 30 + u16(local + 26) + u16(local + 28)
        out.append((path, Data(bytes[start..<(start + size)]), crc))
        at += 46 + nameLength
    }
    return out
}

final class ZipTests: XCTestCase {
    private struct Sample: Decodable {
        struct Entry: Decodable { let path: String; let base64: String }
        let date: [Int]
        let entries: [Entry]
    }

    private func localDate(_ c: [Int]) -> Date {
        let parts = DateComponents(year: c[0], month: c[1], day: c[2], hour: c[3], minute: c[4], second: c[5])
        return Calendar.current.date(from: parts)!
    }

    func testCrc32OfTheCheckString() {
        XCTAssertEqual(crc32(Data("123456789".utf8)), 0xcbf4_3926)
        XCTAssertEqual(crc32(Data()), 0)
    }

    /// The archive HomeSku's `zipStore` wrote for the same entries and the same date, byte for byte.
    func testArchiveIsByteIdenticalToTheTypeScriptOne() throws {
        let sample = try JSONDecoder().decode(Sample.self, from: fixture("stl/zip-sample.json"))
        let entries = sample.entries.map { ExportFile(path: $0.path, data: Data(base64Encoded: $0.base64)!) }
        let zip = zipStore(entries, date: localDate(sample.date))
        let expected = try fixture("stl/zip-sample.zip")
        XCTAssertEqual(zip.count, expected.count)
        XCTAssertTrue(zip == expected, "the archive differs from the TypeScript one")
        // Deterministic: nothing but the entries and the date goes in.
        XCTAssertEqual(zip, zipStore(entries, date: localDate(sample.date)))
    }

    func testTheZipReadsBackWithEveryFileIntact() throws {
        let files = roomStlFiles(try stlAnalysis("demo-studio"))
        let back = try readZip(zipStore(files, date: localDate([2025, 1, 2, 3, 4, 6])))
        XCTAssertEqual(back.map(\.path), files.map(\.path))
        for (entry, file) in zip(back, files) {
            XCTAssertEqual(entry.data, file.data, entry.path)
            XCTAssertEqual(entry.crc, crc32(entry.data), "\(entry.path) crc")
        }
        let empty = try readZip(zipStore([ExportFile(path: "é/vide.txt", data: Data())]))
        XCTAssertEqual(empty[0].path, "é/vide.txt")
    }

    func testAnEmptyArchiveIsJustTheEndRecord() {
        let zip = zipStore([], date: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(zip.count, 22)
        XCTAssertEqual([UInt8](zip.prefix(4)), [0x50, 0x4b, 0x05, 0x06])
    }
}
