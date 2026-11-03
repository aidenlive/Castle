import Foundation

/// Locates `packages/contracts/fixtures` by walking up from this file, so tests read the shared
/// contract fixtures in place (ADR 0002) instead of a copy.
enum Fixtures {
    static let directory: URL = {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<10 {
            let candidate = dir.appendingPathComponent("packages/contracts/fixtures", isDirectory: true)
            if FileManager.default.fileExists(atPath: candidate.appendingPathComponent("messages.json").path) {
                return candidate
            }
            dir.deleteLastPathComponent()
        }
        fatalError("packages/contracts/fixtures not found above \(#filePath)")
    }()

    static func json(_ name: String) throws -> Any {
        let data = try Data(contentsOf: directory.appendingPathComponent(name))
        return try JSONSerialization.jsonObject(with: data)
    }

    struct MessageCase: Sendable, CustomStringConvertible {
        let name: String
        let type: String
        let valid: Bool
        let message: Data
        var description: String { "\(type): \(name)" }
    }

    static func messageCases() -> [MessageCase] {
        guard let root = try? json("messages.json") as? [String: Any], let cases = root["cases"] as? [[String: Any]] else {
            return []
        }
        return cases.compactMap { c in
            guard let name = c["name"] as? String, let type = c["type"] as? String, let valid = c["valid"] as? Bool,
                  let message = c["message"],
                  let data = try? JSONSerialization.data(withJSONObject: message, options: [.fragmentsAllowed]) else { return nil }
            return MessageCase(name: name, type: type, valid: valid, message: data)
        }
    }

    struct SigningVector: Sendable, CustomStringConvertible {
        let name, method, path, timestamp, body, bodySha256, canonical, signature: String
        var description: String { name }
    }

    struct Signing: Sendable {
        let secret: String
        let secretHex: String
        let vectors: [SigningVector]
    }

    static func signing() -> Signing {
        guard let root = try? json("signing.json") as? [String: Any],
              let secret = root["secret"] as? String, let secretHex = root["secretHex"] as? String,
              let vectors = root["vectors"] as? [[String: String]] else {
            return Signing(secret: "", secretHex: "", vectors: [])
        }
        return Signing(secret: secret, secretHex: secretHex, vectors: vectors.compactMap { v in
            guard let name = v["name"], let method = v["method"], let path = v["path"], let ts = v["timestamp"],
                  let body = v["body"], let sha = v["bodySha256"], let canonical = v["canonical"], let sig = v["signature"] else { return nil }
            return SigningVector(name: name, method: method, path: path, timestamp: ts, body: body, bodySha256: sha, canonical: canonical, signature: sig)
        })
    }
}
