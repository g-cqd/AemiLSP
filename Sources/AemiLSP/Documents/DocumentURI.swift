/// A document's URI as the client wrote it, compared as written: LSP's `DocumentUri`. A `file` URI converts to and from a
/// path (RFC 8089), its percent-encoded bytes decoded as UTF-8.
public struct DocumentURI: Sendable, Hashable, Codable, CustomStringConvertible, RawRepresentable {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }

    public init(_ rawValue: String) { self.rawValue = rawValue }

    /// The `file` URI of an absolute path: each byte outside RFC 3986's unreserved characters and `/` is percent-encoded.
    public init(filePath path: String) {
        var encoded = "file://"
        for byte in path.utf8 {
            if Self.isUnreserved(byte) || byte == UInt8(ascii: "/") {
                encoded.unicodeScalars.append(Unicode.Scalar(byte))
            } else {
                let digits = Array("0123456789ABCDEF".utf8)
                encoded += "%"
                encoded.unicodeScalars.append(Unicode.Scalar(digits[Int(byte >> 4)]))
                encoded.unicodeScalars.append(Unicode.Scalar(digits[Int(byte & 0xF)]))
            }
        }
        rawValue = encoded
    }

    /// The path of a `file` URI on this machine (no host, or `localhost`), decoded; nil for another scheme or host, or a
    /// percent sign not followed by two hexadecimal digits.
    public var filePath: String? {
        let bytes = Array(rawValue.utf8)
        let scheme = Array("file://".utf8)
        guard bytes.count >= scheme.count, bytes[..<scheme.count].map({ $0 | 0x20 }) == scheme.map({ $0 | 0x20 }) else {
            return nil
        }
        var rest = bytes[scheme.count...]
        let localhost = Array("localhost".utf8)
        if rest.starts(with: localhost) { rest = rest.dropFirst(localhost.count) }
        guard rest.first == UInt8(ascii: "/") else { return nil }
        // A query or a fragment is not part of the path.
        if let end = rest.firstIndex(where: { $0 == UInt8(ascii: "?") || $0 == UInt8(ascii: "#") }) {
            rest = rest[..<end]
        }
        var decoded: [UInt8] = []
        decoded.reserveCapacity(rest.count)
        var index = rest.startIndex
        while index < rest.endIndex {
            let byte = rest[index]
            guard byte == UInt8(ascii: "%") else {
                decoded.append(byte)
                index += 1
                continue
            }
            guard index + 2 < rest.endIndex, let high = Self.hexValue(rest[index + 1]),
                let low = Self.hexValue(rest[index + 2])
            else { return nil }
            decoded.append(high << 4 | low)
            index += 3
        }
        return String(decoding: decoded, as: UTF8.self)
    }

    public var description: String { rawValue }

    public init(from decoder: any Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    private static func isUnreserved(_ byte: UInt8) -> Bool {
        switch byte {
            case UInt8(ascii: "a") ... UInt8(ascii: "z"), UInt8(ascii: "A") ... UInt8(ascii: "Z"),
                UInt8(ascii: "0") ... UInt8(ascii: "9"), UInt8(ascii: "-"), UInt8(ascii: "."), UInt8(ascii: "_"),
                UInt8(ascii: "~"):
                true
            default:
                false
        }
    }

    private static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
            case UInt8(ascii: "0") ... UInt8(ascii: "9"): byte - UInt8(ascii: "0")
            case UInt8(ascii: "a") ... UInt8(ascii: "f"): byte - UInt8(ascii: "a") + 10
            case UInt8(ascii: "A") ... UInt8(ascii: "F"): byte - UInt8(ascii: "A") + 10
            default: nil
        }
    }
}
