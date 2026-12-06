import Foundation
import Testing
@testable import CastleKit

// Every case in packages/contracts/fixtures/links/ (ADR 0014), the contract Android runs too.
// The JS reference is packages/contracts/test/links.test.mjs.

extension Fixtures {
    struct LinkNormalizeCase: Sendable, CustomStringConvertible {
        let input: String
        let output: String?
        var description: String { "\"\(input)\"" }
    }

    enum LinkOp: Sendable {
        case visit(url: String, title: String?, at: Int64)
        case setRemember(Bool)
        case removeRecent(String)
        case clearRecents
        case favorite(url: String, title: String?, at: Int64)
        case unfavorite(String)
        case rename(url: String, name: String)
        case move(url: String, to: Int)
        /// Anything this parser doesn't know: the test fails rather than skip it.
        case unknown(String)
    }

    struct LinkEntryExpectation: Sendable {
        let url: String
        let title: String?
        let visits: Int?
        let lastVisitedAt: Int64?
    }

    struct LinkExpectation: Sendable {
        var recents: [LinkEntryExpectation]?
        var favorites: [LinkEntryExpectation]?
        var recentsCount: Int?
        var recentsFirst: String?
        var recentsLast: String?
        var isFavorite: [String: Bool] = [:]
        /// Keys this parser doesn't know.
        var unknownKeys: [String] = []
    }

    struct LinkOperationCase: Sendable, CustomStringConvertible {
        let name: String
        let ops: [LinkOp]
        let expect: LinkExpectation
        var description: String { name }
    }

    static func linkCaseObjects(_ file: String) -> [[String: Any]] {
        ((try? json("links/\(file)") as? [String: Any])?["cases"] as? [[String: Any]]) ?? []
    }

    static func linkNormalizeCases() -> [LinkNormalizeCase] {
        linkCaseObjects("normalize.json").compactMap { c in
            guard let input = c["input"] as? String else { return nil }
            return LinkNormalizeCase(input: input, output: c["output"] as? String)
        }
    }

    private static func int64(_ value: Any?) -> Int64? { (value as? NSNumber)?.int64Value }

    static func linkOperationCases() -> [LinkOperationCase] {
        linkCaseObjects("operations.json").compactMap { c in
            guard let name = c["name"] as? String, let rawOps = c["ops"] as? [[String: Any]],
                  let rawExpect = c["expect"] as? [String: Any] else { return nil }
            let ops: [LinkOp] = rawOps.map { o in
                let op = o["op"] as? String ?? ""
                let url = o["url"] as? String ?? ""
                switch op {
                case "visit": return .visit(url: url, title: o["title"] as? String, at: int64(o["at"]) ?? 0)
                case "setRemember": return .setRemember(o["on"] as? Bool ?? true)
                case "removeRecent": return .removeRecent(url)
                case "clearRecents": return .clearRecents
                case "favorite": return .favorite(url: url, title: o["title"] as? String, at: int64(o["at"]) ?? 0)
                case "unfavorite": return .unfavorite(url)
                case "rename": return .rename(url: url, name: o["name"] as? String ?? "")
                case "move": return .move(url: url, to: Int(int64(o["to"]) ?? 0))
                default: return .unknown(op)
                }
            }
            func entries(_ key: String) -> [LinkEntryExpectation]? {
                (rawExpect[key] as? [[String: Any]])?.map { e in
                    LinkEntryExpectation(url: e["url"] as? String ?? "", title: e["title"] as? String,
                                         visits: int64(e["visits"]).map(Int.init), lastVisitedAt: int64(e["lastVisitedAt"]))
                }
            }
            var expect = LinkExpectation()
            expect.recents = entries("recents")
            expect.favorites = entries("favorites")
            expect.recentsCount = int64(rawExpect["recentsCount"]).map(Int.init)
            expect.recentsFirst = rawExpect["recentsFirst"] as? String
            expect.recentsLast = rawExpect["recentsLast"] as? String
            expect.isFavorite = rawExpect["isFavorite"] as? [String: Bool] ?? [:]
            let known: Set<String> = ["recents", "favorites", "recentsCount", "recentsFirst", "recentsLast", "isFavorite"]
            expect.unknownKeys = rawExpect.keys.filter { !known.contains($0) }.sorted()
            return LinkOperationCase(name: name, ops: ops, expect: expect)
        }
    }
}

@Suite("Link library (ADR 0014)")
struct LinkLibraryTests {
    @Test("every fixture case is read")
    func fixturesRead() {
        #expect(Fixtures.linkNormalizeCases().count == Fixtures.linkCaseObjects("normalize.json").count)
        #expect(Fixtures.linkOperationCases().count == Fixtures.linkCaseObjects("operations.json").count)
        #expect(Fixtures.linkNormalizeCases().count >= 13)
        #expect(Fixtures.linkOperationCases().count >= 18)
    }

    @Test("normalize.json", arguments: Fixtures.linkNormalizeCases())
    func normalize(_ c: Fixtures.LinkNormalizeCase) {
        #expect(LinkNormalizer.normalize(c.input) == c.output)
    }

    @Test("operations.json", arguments: Fixtures.linkOperationCases())
    func operations(_ c: Fixtures.LinkOperationCase) {
        var library = LinkLibrary()
        for op in c.ops {
            switch op {
            case let .visit(url, title, at): library.visit(url, title: title, at: at)
            case let .setRemember(on): library.setRemember(on)
            case let .removeRecent(url): library.removeRecent(url)
            case .clearRecents: library.clearRecents()
            case let .favorite(url, title, at): library.favorite(url, title: title, at: at)
            case let .unfavorite(url): library.unfavorite(url)
            case let .rename(url, name): library.rename(url, name: name)
            case let .move(url, to): library.move(url, to: to)
            case let .unknown(name): Issue.record("unknown op \(name)")
            }
        }
        let e = c.expect
        #expect(e.unknownKeys.isEmpty, "unknown expect keys \(e.unknownKeys)")
        if let want = e.recents {
            compare(library.recents.map { r -> Row in (r.url, r.title, r.visits, r.lastVisitedAt) }, want, "recents")
        }
        if let want = e.favorites {
            compare(library.favorites.map { f -> Row in (f.url, f.title, nil, nil) }, want, "favorites")
        }
        if let count = e.recentsCount { #expect(library.recents.count == count) }
        if let first = e.recentsFirst { #expect(library.recents.first?.url == first) }
        if let last = e.recentsLast { #expect(library.recents.last?.url == last) }
        for (url, want) in e.isFavorite {
            #expect(library.isFavorite(url) == want, "\(url)")
        }
    }

    /// As the reference: same length; each listed field equal, `url` compared normalised.
    private typealias Row = (url: String, title: String, visits: Int?, lastVisitedAt: Int64?)

    private func compare(_ actual: [Row], _ want: [Fixtures.LinkEntryExpectation], _ list: String) {
        #expect(actual.count == want.count, "\(list): \(actual.map { $0.url })")
        guard actual.count == want.count else { return }
        for (i, w) in want.enumerated() {
            let a = actual[i]
            #expect(a.0 == LinkNormalizer.normalize(w.url), "\(list)[\(i)].url")
            if let title = w.title { #expect(a.1 == title, "\(list)[\(i)].title") }
            if let visits = w.visits { #expect(a.2 == visits, "\(list)[\(i)].visits") }
            if let at = w.lastVisitedAt { #expect(a.3 == at, "\(list)[\(i)].lastVisitedAt") }
        }
    }

    @Test("kept parameters keep their spelling and order")
    func keepsQueryText() {
        #expect(LinkNormalizer.normalize("https://a.example/s?q=a%20b&utm_source=x&b=c+d&a=1")
                == "https://a.example/s?q=a%20b&b=c+d&a=1")
        #expect(LinkNormalizer.normalize("https://a.example/s?UTM_Campaign=1&%73i=2&z") == "https://a.example/s?z")
        #expect(LinkNormalizer.normalize("https://user:pw@a.example/x") == "https://a.example/x")
        #expect(LinkNormalizer.normalize("https://a.example/?") == "https://a.example")
    }

    @Test("titles fall back to the host without www")
    func hostTitles() {
        #expect(LinkNormalizer.displayHost("https://www.c.example:8443/three") == "c.example")
        #expect(LinkNormalizer.displayHost("http://[::1]:8080/a") == "[::1]")
    }

    @Test("favourites stop at 500; names stop at 200 characters")
    func caps() {
        var library = LinkLibrary()
        for i in 0..<LinkLibrary.maxFavorites { library.favorite("https://f.example/\(i)", title: nil, at: Int64(i)) }
        #expect(!library.favorite("https://f.example/extra", title: nil, at: 9999))
        #expect(library.favorites.count == LinkLibrary.maxFavorites)
        library.rename("https://f.example/0", name: String(repeating: "x", count: 250))
        #expect(library.favorites[0].title.count == LinkLibrary.maxNameLength)
    }

    @Test("a late title replaces the recent's without counting a visit")
    func refreshTitle() {
        var library = LinkLibrary()
        library.visit("https://a.example/one", title: nil, at: 1)
        #expect(library.refreshTitle("https://a.example/one#x", title: " One "))
        #expect(library.recents[0].title == "One")
        #expect(library.recents[0].visits == 1)
        #expect(!library.refreshTitle("https://a.example/one", title: "  "))
    }

    @Test("links.json v1 round trip; remember is not in the file")
    func roundTrip() throws {
        var library = LinkLibrary()
        library.visit("https://a.example/one?utm_source=x", title: "One", at: 5)
        library.favorite("https://b.example/two", title: "Two", at: 6)
        library.rename("https://b.example/two", name: "Mine")
        let data = try JSONEncoder().encode(library)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == ["version", "recents", "favorites"])
        #expect(object["version"] as? Int == 1)
        let fav = try #require((object["favorites"] as? [[String: Any]])?.first)
        #expect(fav["title"] as? String == "Mine")
        #expect(fav["pageTitle"] as? String == "Two")
        let back = try JSONDecoder().decode(LinkLibrary.self, from: data)
        #expect(back == library)
    }

    @Test("a corrupt file starts empty and is kept as links.json.bad")
    func corruptFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("links-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent(LinkLibraryFile.fileName)

        #expect(LinkLibraryFile.load(from: file) == LinkLibrary())

        try Data("{ not json".utf8).write(to: file)
        let loaded = LinkLibraryFile.load(from: file)
        #expect(loaded.recents.isEmpty && loaded.favorites.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        let bad = LinkLibraryFile.badURL(for: file)
        #expect(bad.lastPathComponent == "links.json.bad")
        #expect(try Data(contentsOf: bad) == Data("{ not json".utf8))

        try Data(#"{"version":2,"recents":[],"favorites":[]}"#.utf8).write(to: file)
        #expect(LinkLibraryFile.load(from: file) == LinkLibrary())
        #expect(FileManager.default.fileExists(atPath: bad.path))

        LinkLibraryFile.update(at: file, remember: true) { $0.visit("https://a.example/", title: nil, at: 1) }
        #expect(LinkLibraryFile.load(from: file).recents.map(\.url) == ["https://a.example"])
        LinkLibraryFile.update(at: file, remember: false) { $0.visit("https://b.example/", title: nil, at: 2) }
        #expect(LinkLibraryFile.load(from: file).recents.count == 1)
    }

    @Test("a decoded file goes through the same rules")
    func sanitizesOnLoad() throws {
        let json = #"""
        {"version":1,
         "recents":[{"url":"HTTPS://A.example/one#x","title":"","visits":0,"lastVisitedAt":1},
                    {"url":"https://a.example/one","title":"Dup","visits":3,"lastVisitedAt":2},
                    {"url":"ftp://x/y","title":"No","visits":1,"lastVisitedAt":3}],
         "favorites":[{"url":"https://b.example/","title":"B"}]}
        """#
        let library = try JSONDecoder().decode(LinkLibrary.self, from: Data(json.utf8))
        #expect(library.recents.map(\.url) == ["https://a.example/one"])
        #expect(library.recents[0].title == "a.example")
        #expect(library.recents[0].visits == 1)
        #expect(library.favorites.first?.url == "https://b.example")
        #expect(library.favorites.first?.pageTitle == "B")
    }
}
