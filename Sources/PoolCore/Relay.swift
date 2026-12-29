import Foundation
import Network
import CryptoKit
import CommonCrypto

/// The few parts of MQTT 3.1.1 that are needed to pass short messages on through a public message service.
final class Mqtt {
    private let host: String, port: UInt16; private var c: NWConnection?, inbox = Data(), beat: Timer?, dead = false, topics: [String] = [], heardAt = Date(), run = 0
    var got: ((String, Data) -> Void)?, up: (() -> Void)?; private(set) var ready = false
    init(_ host: String, _ port: UInt16) { self.host = host; self.port = port }
    func start(_ t: [String]) { topics = t; dial(); beat = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in guard let self, self.ready else { return }; if Date().timeIntervalSince(self.heardAt) > 26 { self.again() } else { self.raw(0xC0, Data()) } } }
    func stop() { dead = true; ready = false; beat?.invalidate(); beat = nil; if let c { c.send(content: Data([0xE0, 0]), completion: .contentProcessed { _ in c.cancel() }) }; c = nil }
    private func dial() {
        guard !dead else { return }; run += 1; let n = run, t = NWProtocolTCP.Options(); t.noDelay = true; t.connectionTimeout = 6; inbox = Data(); ready = false; heardAt = Date()
        let k = NWConnection(host: .init(host), port: .init(rawValue: port)!, using: NWParameters(tls: .init(), tcp: t)); c = k
        k.stateUpdateHandler = { [weak self] s in guard let self, self.run == n else { return }; switch s {
            case .ready: self.raw(0x10, Self.str("MQTT") + Data([4, 2, 0, 30]) + Self.str("bk" + Relay.token(9))); self.read(n)
            case .failed, .waiting: self.again(); default: break } }
        k.start(queue: .main)
    }
    /// The line dropped: try once more in a moment. What was not received is sent again anyway.
    private func again() { guard !dead else { return }; ready = false; run += 1; c?.cancel(); c = nil; let n = run; DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in if let self, self.run == n { self.dial() } } }
    private static func str(_ s: String) -> Data { let d = Data(s.utf8); return Data([UInt8(d.count >> 8), UInt8(d.count & 255)]) + d }
    private func raw(_ kind: UInt8, _ body: Data) { var n = body.count, d = Data([kind]); repeat { var b = UInt8(n & 127); n >>= 7; if n > 0 { b |= 128 }; d.append(b) } while n > 0; c?.send(content: d + body, completion: .contentProcessed { _ in }) }
    func publish(_ topic: String, _ d: Data) { if ready { raw(0x30, Self.str(topic) + d) } }
    private func read(_ n: Int) { c?.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] d, _, done, e in guard let self, self.run == n, !self.dead else { return }; if let d { self.heardAt = Date(); self.inbox.append(d); self.parse() }; if e != nil || done { self.again() } else if self.run == n { self.read(n) } } }
    private func parse() {
        while true {
            let b = [UInt8](inbox.prefix(5)); guard b.count >= 2 else { return }; var n = 0, at = 1, shift = 0; while true { guard at < b.count, at < 5 else { return }; n |= Int(b[at] & 127) << shift; shift += 7; at += 1; if b[at - 1] & 128 == 0 { break } }
            guard n < 1 << 20 else { again(); return }; guard inbox.count >= at + n else { return }; let body = Data(inbox.dropFirst(at).prefix(n)); inbox = Data(inbox.dropFirst(at + n))
            switch b[0] >> 4 {
            case 2: guard body.count == 2, body[1] == 0 else { again(); return }; raw(0x82, Data([0, 1]) + topics.reduce(Data()) { $0 + Self.str($1) + Data([0]) })
            case 9: ready = true; up?()
            case 3: guard body.count > 2 else { continue }; let k = Int(body[0]) << 8 | Int(body[1]); guard body.count >= 2 + k else { continue }; got?(String(decoding: body[2..<(2 + k)], as: UTF8.self), Data(body[(2 + k)...]))
            default: break }
        }
    }
}

/// Playing over the internet with a short code. The code picks the message service and makes the secret key, so whoever runs the service only sees scrambled bytes.
public final class Relay {
    static let services: [(String, UInt16)] = [("broker.emqx.io", 8883), ("broker.hivemq.com", 8883), ("test.mosquitto.org", 8886)], letters = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789"), size = 6
    static func token(_ n: Int) -> String { String((0..<n).map { _ in letters[Int.random(in: 0..<letters.count)] }) }
    public static func newCode(service: Int) -> String { let first = letters.indices.filter { $0 % services.count == service }.randomElement()!; return String(letters[first]) + token(size - 1) }
    /// What somebody typed, tidied up. Letters that are never used are taken for the ones they look like.
    public static func clean(_ s: String) -> String? { let t = s.uppercased().compactMap { c -> Character? in let k: Character = c == "O" ? "Q" : c == "0" ? "Q" : c == "1" || c == "I" || c == "L" ? "J" : c; return letters.contains(k) ? k : nil }; return t.count == size ? String(t) : nil }

    let host: Bool; var joined: ((Wire) -> Void)?, up: (() -> Void)?; private let line: Mqtt, topic: String, key: SymmetricKey, me = Relay.token(10); private var wires: [String: FarWire] = [:]
    init(_ code: String, host: Bool) {
        self.host = host; let n = Self.letters.firstIndex(of: code.first!)! % Self.services.count; line = Mqtt(Self.services[n].0, Self.services[n].1)
        // Slow on purpose, so that nobody can run through all the codes.
        var out = [UInt8](repeating: 0, count: 48); let salt = Array("break king 1".utf8); _ = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), code, code.utf8.count, salt, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 300_000, &out, 48)
        topic = "breakking/" + out[0..<16].map { String(format: "%02x", $0) }.joined(); key = SymmetricKey(data: out[16...])
    }
    func start() { line.got = { [weak self] t, d in self?.heard(t, d) }; line.up = { [weak self] in self?.up?() }; line.start(host ? [topic + "/h"] : [topic + "/" + me, topic + "/all"]) }
    func stop() { for w in wires.values { w.end() }; wires = [:]; line.stop() }
    private func post(_ to: String, _ p: Packet) { let t = topic + "/" + to; guard let d = try? JSONEncoder().encode(p), let s = try? ChaChaPoly.seal(d, using: key, authenticating: Data(t.utf8)) else { return }; line.publish(t, s.combined) }
    /// To everybody at once. The services drop messages above some ten a second, so they travel together.
    private var held: [Message] = [], shouted = Date.distantPast, waiting = false
    func shout(_ m: Message) {
        held.append(m); if waiting { return }; let gap = 0.13 - Date().timeIntervalSince(shouted); if gap <= 0 { flush(); return }
        waiting = true; DispatchQueue.main.asyncAfter(deadline: .now() + gap) { [weak self] in self?.waiting = false; self?.flush() }
    }
    private func flush() { guard !held.isEmpty else { return }; let l = held.suffix(16); held = []; shouted = Date(); post("all", Packet(from: "host", seq: 0, ack: 0, m: l.first, more: l.count > 1 ? Array(l.dropFirst()) : nil)) }
    func guest() -> Wire { let w = FarWire { [weak self] p in guard let self else { return }; var p = p; p.from = self.me; self.post("h", p) }; wires["host"] = w; return w }
    private func heard(_ t: String, _ d: Data) {
        guard d.count < 32768, let b = try? ChaChaPoly.SealedBox(combined: d), let o = try? ChaChaPoly.open(b, using: key, authenticating: Data(t.utf8)), let p = try? JSONDecoder().decode(Packet.self, from: o) else { return }
        if let w = wires[p.from] { if w.over { wires[p.from] = nil } else { w.take(p) }; return }
        // A new guest starts with its first message. Anything else is from a visit that is over.
        guard host, p.seq == 1, p.m != nil, wires.count < 40, p.from.count == 10 else { return }; let who = p.from, w = FarWire { [weak self] q in var q = q; q.from = "host"; self?.post(who, q) }; wires[who] = w; joined?(w); w.take(p)
    }
}
public struct Packet: Codable { var from: String, seq: Int, ack: Int, m: Message?, bye: Bool?, more: [Message]?
    init(from: String = "", seq: Int, ack: Int, m: Message? = nil, bye: Bool? = nil, more: [Message]? = nil) { self.from = from; self.seq = seq; self.ack = ack; self.m = m; self.bye = bye; self.more = more } }

/// A Mac somewhere on the internet. Everything but a moving cue is numbered, and sent again until the other side has it.
public final class FarWire: Wire {
    private let out: (Packet) -> Void; private var wait: [(seq: Int, m: Message)] = [], next = 1, have = 0, early: [Int: Message] = [:], last = Date(), sent = Date.distantPast, beat: Timer?
    static var patience = 16.0
    public init(_ out: @escaping (Packet) -> Void) { self.out = out }
    override var far: Bool { true }
    override public func open() { beat = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }; ready?(self) }
    override func shut() { beat?.invalidate(); beat = nil; for _ in 0..<2 { out(Packet(seq: 0, ack: have, bye: true)) } }
    private func tick() {
        let now = Date(); if now.timeIntervalSince(last) > Self.patience { end(); return }
        if now.timeIntervalSince(sent) > (wait.isEmpty ? 2.5 : 0.8) { sent = now; if wait.isEmpty { out(Packet(seq: 0, ack: have)) } else { for q in wait.prefix(8) { out(Packet(seq: q.seq, ack: have, m: q.m)) } } }
    }
    override public func send(_ m: Message) {
        guard !over else { return }; if m.loose { out(Packet(seq: 0, ack: have, m: m)); return }
        wait.append((next, m)); if wait.count > 200 { end(); return }; sent = Date(); out(Packet(seq: next, ack: have, m: m)); next += 1
    }
    public func take(_ p: Packet) {
        guard !over else { return }; last = Date(); wait.removeAll { $0.seq <= p.ack }; if p.bye == true { end(); return }
        guard let m = p.m else { return }; if p.seq == 0 { got?(self, m); for q in (p.more ?? []).prefix(16) { if q.loose { got?(self, q) } }; return }
        // One that came too soon is kept until the ones before it are here.
        if p.seq > have && p.seq < have + 200 { early[p.seq] = m }; var now: [Message] = []; while let q = early.removeValue(forKey: have + 1) { have += 1; now.append(q) }; out(Packet(seq: 0, ack: have)); for q in now { got?(self, q) }
    }
}
