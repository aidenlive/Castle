import Foundation

/// The request line and headers of an HTTP/1.1 request.
public struct HTTPRequestHead: Sendable, Hashable {
    public var method: String
    public var target: String
    public var version: String
    /// Header names lower-cased.
    public var headers: [String: String]

    public var path: String {
        String(target.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
    }

    /// Parses everything up to the blank line. Returns nil when the head is malformed.
    public static func parse(_ data: Data) -> HTTPRequestHead? {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { return nil }
        let headText = text.components(separatedBy: "\r\n\r\n").first ?? text
        let lines = headText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count == 3, parts[2].hasPrefix("HTTP/1.") else { return nil }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() where !line.isEmpty {
            guard let colon = line.firstIndex(of: ":") else { return nil }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[name] = headers[name].map { "\($0), \(value)" } ?? value
        }
        return HTTPRequestHead(method: String(parts[0]), target: String(parts[1]), version: String(parts[2]), headers: headers)
    }

    /// Index just past `\r\n\r\n`, if the buffer holds a complete head.
    public static func headEnd(in data: Data) -> Int? {
        let marker: [UInt8] = [13, 10, 13, 10]
        guard data.count >= 4 else { return nil }
        let bytes = [UInt8](data)
        var i = 0
        while i + 3 < bytes.count {
            if bytes[i] == marker[0] && bytes[i + 1] == marker[1] && bytes[i + 2] == marker[2] && bytes[i + 3] == marker[3] {
                return i + 4
            }
            i += 1
        }
        return nil
    }
}

/// A single-range `Range` header resolved against a file size (RFC 9110 §14).
public enum ByteRangeResult: Sendable, Hashable {
    /// No usable Range header: send the whole body with 200.
    case full
    /// Inclusive byte range: send 206.
    case partial(start: Int64, end: Int64)
    /// The range starts past the end: send 416.
    case unsatisfiable
}

public enum ByteRange {
    public static func resolve(_ header: String?, size: Int64) -> ByteRangeResult {
        guard let header = header?.trimmingCharacters(in: .whitespaces), !header.isEmpty else { return .full }
        let lower = header.lowercased()
        guard lower.hasPrefix("bytes=") else { return .full }
        let spec = lower.dropFirst("bytes=".count).trimmingCharacters(in: .whitespaces)
        // Multi-range requests are answered with the full body; the RFC allows ignoring Range.
        guard !spec.contains(",") else { return .full }
        let bounds = spec.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard bounds.count == 2 else { return .full }
        let (a, b) = (bounds[0], bounds[1])
        if a.isEmpty {
            // Suffix: last N bytes.
            guard let n = Int64(b), n >= 0 else { return .full }
            guard n > 0, size > 0 else { return .unsatisfiable }
            return .partial(start: max(0, size - n), end: size - 1)
        }
        guard let start = Int64(a), start >= 0 else { return .full }
        guard start < size else { return .unsatisfiable }
        if b.isEmpty { return .partial(start: start, end: size - 1) }
        guard let end = Int64(b), end >= start else { return .full }
        return .partial(start: start, end: min(end, size - 1))
    }
}

/// Response head writer.
public struct HTTPResponseHead: Sendable, Hashable {
    public var status: Int
    public var headers: [(String, String)]

    public init(status: Int, headers: [(String, String)] = []) {
        self.status = status; self.headers = headers
    }

    public static func == (l: Self, r: Self) -> Bool {
        l.status == r.status && l.headers.map { "\($0.0):\($0.1)" } == r.headers.map { "\($0.0):\($0.1)" }
    }

    public func hash(into h: inout Hasher) {
        h.combine(status)
        for (k, v) in headers { h.combine(k); h.combine(v) }
    }

    public var data: Data {
        var s = "HTTP/1.1 \(status) \(Self.reason(status))\r\n"
        for (k, v) in headers { s += "\(k): \(v)\r\n" }
        s += "\r\n"
        return Data(s.utf8)
    }

    public static func reason(_ status: Int) -> String {
        switch status {
        case 200: "OK"
        case 204: "No Content"
        case 206: "Partial Content"
        case 400: "Bad Request"
        case 404: "Not Found"
        case 405: "Method Not Allowed"
        case 416: "Range Not Satisfiable"
        case 431: "Request Header Fields Too Large"
        case 500: "Internal Server Error"
        default: "Status"
        }
    }
}
