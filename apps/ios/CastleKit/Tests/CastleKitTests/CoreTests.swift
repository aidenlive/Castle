import Foundation
import Testing
@testable import CastleKit

private func item(_ id: String, kind: MediaKind = .video, container: MediaContainer = .mp4) -> MediaItem {
    MediaItem(id: id, url: "http://192.168.1.20:47631/m/t/\(id).mp4", kind: kind, format: .progressive, container: container, title: id)
}

@Suite("Receiver registry")
struct RegistryTests {
    @Test("a Roku found by ECP and by CRP is one receiver, CRP preferred")
    func mergeByHost() async {
        let r = ReceiverRegistry()
        let host = "192.168.1.40"
        await r.record(Sighting(identity: "roku:YJ00AB123456", aliases: [Sighting.hostAlias(host)], name: "Living Room Roku Ultra",
                                model: "4802X", kind: .roku, endpoint: Endpoint(.ecp, host: host, port: 8060)))
        await r.record(Sighting(identity: "crp:rk-YJ00AB123456", aliases: [Sighting.hostAlias(host)], name: "Living Room",
                                kind: .roku, endpoint: Endpoint(.crp, host: host, port: 47630, pairing: .required)))
        let all = await r.snapshot()
        #expect(all.count == 1)
        let rx = all[0]
        #expect(rx.id == "roku:YJ00AB123456")
        #expect(rx.name == "Living Room")
        #expect(rx.model == "4802X")
        #expect(rx.bestEndpoint?.endpointProtocol == .crp)
        #expect(rx.endpoints.map(\.endpointProtocol) == [.crp, .ecp])
        #expect(!rx.isReady)
    }

    @Test("a repeat sighting replaces the endpoint, not duplicates it")
    func replace() async {
        let r = ReceiverRegistry()
        await r.record(Sighting(identity: "cast:abc", aliases: ["host:10.0.0.9"], name: "Kitchen", kind: .chromecast, endpoint: Endpoint(.cast, host: "10.0.0.9", port: 8009)))
        await r.record(Sighting(identity: "cast:abc", aliases: ["host:10.0.0.12"], name: "Kitchen", kind: .chromecast, endpoint: Endpoint(.cast, host: "10.0.0.12", port: 8009)))
        let rx = await r.snapshot()
        #expect(rx.count == 1)
        #expect(rx[0].endpoints.count == 1)
        #expect(rx[0].endpoints[0].host == "10.0.0.12")
        #expect(rx[0].isReady)
    }

    @Test("two receivers linked by a later sighting are folded together")
    func fold() async {
        let r = ReceiverRegistry()
        let t0 = Date(timeIntervalSince1970: 1_000)
        await r.record(Sighting(identity: "upnp:uuid-1", aliases: ["host:10.0.0.7"], name: "[TV] Samsung", kind: .tv,
                                endpoint: Endpoint(.dlna, host: "10.0.0.7"), seenAt: t0))
        await r.record(Sighting(identity: "cast:xyz", aliases: ["host:10.0.0.8"], name: "Living TV", kind: .tv,
                                endpoint: Endpoint(.cast, host: "10.0.0.8"), seenAt: t0.addingTimeInterval(1)))
        #expect(await r.snapshot().count == 2)
        // A CRP receiver that both hosts claim (contrived, but exercises the fold).
        await r.record(Sighting(identity: "crp:tv-1", aliases: ["host:10.0.0.7", "host:10.0.0.8"], name: "Den", kind: .tv, endpoint: Endpoint(.crp, host: "10.0.0.7")))
        let rx = await r.snapshot()
        #expect(rx.count == 1)
        #expect(Set(rx[0].endpoints.map(\.endpointProtocol)) == [.crp, .cast, .dlna])
        #expect(rx[0].name == "Den")
        #expect(rx[0].id == "upnp:uuid-1")
    }

    @Test("removing the last endpoint removes the receiver; updates stream snapshots")
    func removeAndStream() async {
        let r = ReceiverRegistry()
        let stream = await r.updates()
        var it = stream.makeAsyncIterator()
        let initial = await it.next()
        #expect(initial?.isEmpty == true)
        await r.record(Sighting(identity: "cast:a", name: "A", kind: .chromecast, endpoint: Endpoint(.cast, host: "10.0.0.2")))
        let afterAdd = await it.next()
        #expect(afterAdd?.count == 1)
        await r.remove(.cast, fromKey: "cast:a")
        let afterRemove = await it.next()
        #expect(afterRemove?.isEmpty == true)
    }

    @Test("best endpoint follows crp › cast › airplay › dlna › ecp")
    func preference() {
        let rx = Receiver(id: "x", name: "x", kind: .tv, endpoints: [
            Endpoint(.ecp, host: "h"), Endpoint(.dlna, host: "h"), Endpoint(.airplay, host: ""), Endpoint(.cast, host: "h"),
        ])
        #expect(rx.bestEndpoint?.endpointProtocol == .cast)
        #expect(EndpointProtocol.allCases.sorted() == [.crp, .cast, .airplay, .dlna, .ecp])
    }
}

@Suite("App-side queue")
struct AppQueueTests {
    @Test("next runs to the end, then ends; repeat all wraps")
    func next() throws {
        var q = AppQueue(items: [item("a"), item("b")])
        #expect(q.current?.id == "a")
        let second = try q.next()
        #expect(second?.id == "b")
        let past = try q.next()
        #expect(past == nil)
        #expect(q.ended)
        #expect(q.apply(to: .idle()).state == .ended)
        q.repeatMode = .all
        _ = try q.jump(to: "b")
        let wrapped = try q.next()
        #expect(wrapped?.id == "a")
    }

    @Test("previous restarts after 5 s, else goes back")
    func previous() throws {
        var q = AppQueue(items: [item("a"), item("b")], startIndex: 1)
        let p1 = try q.previous(positionMs: 6000)
        #expect(p1.item.id == "b" && p1.restart)
        let p2 = try q.previous(positionMs: 1000)
        #expect(p2.item.id == "a" && !p2.restart)
        let p3 = try q.previous(positionMs: 0)
        #expect(p3.item.id == "a" && p3.restart)
    }

    @Test("an ended item honours repeat one")
    func repeatOne() {
        var q = AppQueue(items: [item("a"), item("b")], repeatMode: .one)
        let again = q.itemDidEnd()
        #expect(again?.id == "a")
        q.repeatMode = .off
        let next = q.itemDidEnd()
        #expect(next?.id == "b")
        let none = q.itemDidEnd()
        #expect(none == nil)
    }

    @Test("add while idle starts the first added item; add next inserts after current")
    func add() throws {
        var q = AppQueue()
        let started = try q.add([item("a"), item("b")])
        #expect(started?.id == "a")
        let inserted = try q.add([item("c")], position: .next)
        #expect(inserted == nil)
        #expect(q.items.map(\.id) == ["a", "c", "b"])
        var copy = q
        #expect(throws: AppQueue.QueueError.duplicateId("a")) { try copy.add([item("a")]) }
    }

    @Test("remove follows the CRP rules")
    func remove() throws {
        var q = AppQueue(items: [item("a"), item("b"), item("c")], startIndex: 1)
        let r1 = try q.remove(["b"])
        #expect(r1.currentRemoved && r1.nowPlaying?.id == "c")
        let r2 = try q.remove(["a"])
        #expect(!r2.currentRemoved && q.current?.id == "c" && q.index == 0)
        let r3 = try q.remove(["c"])
        #expect(r3.currentRemoved && r3.nowPlaying == nil && q.current == nil)
        var copy = q
        #expect(throws: AppQueue.QueueError.unknownId("z")) { try copy.remove(["z"]) }
    }

    @Test("removing the current last item plays the new last item")
    func removeLast() throws {
        var q = AppQueue(items: [item("a"), item("b")], startIndex: 1)
        let r = try q.remove(["b"])
        #expect(r.nowPlaying?.id == "a")
    }

    @Test("move keeps the current item current")
    func move() throws {
        var q = AppQueue(items: [item("a"), item("b"), item("c")], startIndex: 0)
        try q.move("c", to: 0)
        #expect(q.items.map(\.id) == ["c", "a", "b"])
        #expect(q.current?.id == "a")
    }
}

@Suite("Compatibility")
struct CompatibilityTests {
    static let roku = Capabilities(
        kinds: [.video, .audio, .image], formats: [.hls, .dash, .progressive],
        containers: [.mp4, .mov, .mkv, .ts, .mp3, .aac, .flac, .jpeg, .png],
        videoCodecs: ["h264", "hevc"], audioCodecs: ["aac", "ac3", "mp3"], textTrackFormats: [.webvtt, .srt],
        maxVideoHeight: 2160, queue: true, seek: true, volume: false, requestHeaders: true)

    @Test("a playable item passes")
    func ok() {
        let v = CompatibilityCheck.check(item("a"), against: Self.roku, hints: MediaHints(videoCodec: "avc1", audioCodec: "aac", videoHeight: 1080))
        #expect(v.reason == nil)
    }

    @Test("each refusal names its reason in words")
    func reasons() {
        let webm = CompatibilityCheck.check(item("w", container: .webm), against: Self.roku)
        #expect(webm.reason == .container(.webm))
        #expect(webm.reason?.message == "This TV can't play WebM files.")

        let av1 = CompatibilityCheck.check(item("v"), against: Self.roku, hints: MediaHints(videoCodec: "av1", bitDepth: 10))
        #expect(av1.reason?.message == "This TV can't play AV1 10-bit.")

        var cast = Self.roku
        cast.videoCodecs = ["h264", "vp9"]
        let hevc10 = CompatibilityCheck.check(item("h"), against: cast, hints: MediaHints(videoCodec: "hvc1", bitDepth: 10))
        #expect(hevc10.reason?.message == "This TV can't play HEVC 10-bit.")

        var noImages = Self.roku
        noImages.kinds = [.video, .audio]
        #expect(CompatibilityCheck.check(item("p", kind: .image, container: .jpeg), against: noImages).reason == .kind(.image))

        let big = CompatibilityCheck.check(item("b"), against: cast, hints: MediaHints(videoCodec: "h264", videoHeight: 4320))
        #expect(big.reason == .resolution(height: 4320, max: 2160))

        #expect(CompatibilityCheck.check(item("d"), against: Self.roku, hints: MediaHints(isProtected: true)).reason == .protected)

        var headered = item("x")
        headered.headers = ["Referer": "https://example.org"]
        var noHeaders = Self.roku
        noHeaders.requestHeaders = false
        #expect(CompatibilityCheck.check(headered, against: noHeaders).reason == .requestHeaders)
    }

    @Test("partition keeps order and drops nothing silently")
    func partition() {
        let (ok, refused) = CompatibilityCheck.partition(
            [(item("a"), nil), (item("b", container: .webm), nil), (item("c"), nil)], against: Self.roku)
        #expect(ok.map(\.id) == ["a", "c"])
        #expect(refused.map { $0.0.id } == ["b"])
    }

    @Test("unsupported subtitle formats are dropped from the item, not refused")
    func tracks() {
        var i = item("s")
        i.textTracks = [TextTrack(id: "en", url: "http://h/en.vtt", language: "en", format: .webvtt),
                        TextTrack(id: "fr", url: "http://h/fr.ttml", language: "fr", format: .ttml)]
        guard case let .playable(adjusted) = CompatibilityCheck.check(i, against: Self.roku) else { Issue.record("refused"); return }
        #expect(adjusted.textTracks?.map(\.id) == ["en"])
    }
}

@Suite("Subnet sweep")
struct SweepTests {
    @Test("targets are the /24 minus self")
    func targets() {
        let t = SubnetSweep.targets(around: "192.168.1.20", excluding: ["192.168.1.1"])
        #expect(t.count == 252)
        #expect(!t.contains("192.168.1.20"))
        #expect(t.first == "192.168.1.2")
        #expect(t.last == "192.168.1.254")
        #expect(SubnetSweep.targets(around: "not an ip").isEmpty)
    }

    actor Gauge {
        var running = 0, peak = 0
        func enter() { running += 1; peak = max(peak, running) }
        func leave() { running -= 1 }
    }

    @Test("runs at most 32 probes at once and times out slow ones")
    func concurrency() async {
        let gauge = Gauge()
        let hosts = SubnetSweep.targets(around: "10.0.0.1")
        let sweep = SubnetSweep(concurrency: 32, timeout: .milliseconds(200))
        let hits = await sweep.collect(hosts: hosts) { host -> String? in
            await gauge.enter()
            var result: String? = nil
            if host == "10.0.0.40" {
                result = host
            } else if host == "10.0.0.41" {
                try? await Task.sleep(for: .seconds(5))
                result = host
            } else {
                try? await Task.sleep(for: .milliseconds(5))
            }
            await gauge.leave()
            return result
        }
        #expect(hits == ["10.0.0.40"])
        #expect(await gauge.peak <= 32)
        #expect(await gauge.peak > 1)
    }

    @Test("IPv4 parsing")
    func ipv4() {
        #expect(LanIPv4("192.168.1.20")?.isPrivate == true)
        #expect(LanIPv4("8.8.8.8")?.isPrivate == false)
        #expect(LanIPv4("256.1.1.1") == nil)
        #expect(LanIPv4("1.2.3") == nil)
    }
}

@Suite("HTTP parsing")
struct HTTPParsingTests {
    @Test("Range resolution", arguments: [
        ("bytes=0-99", ByteRangeResult.partial(start: 0, end: 99)),
        ("bytes=900-", .partial(start: 900, end: 999)),
        ("bytes=-100", .partial(start: 900, end: 999)),
        ("bytes=990-2000", .partial(start: 990, end: 999)),
        ("bytes=1000-", .unsatisfiable),
        ("bytes=0-1,5-6", .full),
        ("items=0-1", .full),
        ("bytes=9-3", .full),
    ])
    func range(_ header: String, _ expected: ByteRangeResult) {
        #expect(ByteRange.resolve(header, size: 1000) == expected)
    }

    @Test("request head parsing")
    func head() throws {
        let raw = Data("GET /m/abc/clip.mp4?x=1 HTTP/1.1\r\nHost: 10.0.0.2:47631\r\nRange: bytes=0-\r\n\r\n".utf8)
        #expect(HTTPRequestHead.headEnd(in: raw) == raw.count)
        let h = try #require(HTTPRequestHead.parse(raw))
        #expect(h.method == "GET")
        #expect(h.path == "/m/abc/clip.mp4")
        #expect(h.headers["range"] == "bytes=0-")
        #expect(HTTPRequestHead.parse(Data("NONSENSE\r\n\r\n".utf8)) == nil)
    }

    @Test("tokens are 128-bit and paths must match exactly")
    func tokens() {
        var table = MediaTokenTable()
        let f = table.publish(fileURL: URL(fileURLWithPath: "/tmp/My Clip (1).mp4"))
        #expect(f.token.count == 32)
        #expect(f.name == "My-Clip--1-.mp4")
        #expect(f.contentType == "video/mp4")
        #expect(table.lookup(path: f.path) == f)
        #expect(table.lookup(path: "/m/\(f.token)/other.mp4") == nil)
        #expect(table.lookup(path: "/m/\(MediaTokenTable.newToken())/\(f.name)") == nil)
        #expect(MediaTokenTable.newToken() != MediaTokenTable.newToken())
        table.revokeAll()
        #expect(table.lookup(path: f.path) == nil)
    }
}
