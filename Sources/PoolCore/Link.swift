import Foundation
import Network
import simd

/// What Macs tell each other. The one that hosts passes everything on and plays for the bots.
public enum Message: Codable {
    case hello(version: Int, name: String, color: Int, cue: Int)
    case welcome(id: Int)
    case refused(String)
    case lobby([Player], Setup)
    case start([Player], Setup)
    /// Where somebody's cue is while they aim. It may get lost.
    case aim(id: Int, n: Int, angle: Double, draw: Double, x: Double, y: Double)
    /// A shot with what came of it. `n` counts the shots of the game.
    case shot(id: Int, n: Int, Shot, Outcome)
    /// Chaos. Where somebody is and what they are doing (may get lost), a thrown ball, a swing at someone, and what it did.
    case body(id: Int, x: Double, y: Double, face: Double, pose: Int)
    case toss(id: Int, from: V3, v: V3, what: Int)
    case smack(id: Int, at: Int, what: Int)
    /// Something loud, wet, dusty or bright that everybody near it notices.
    case use(id: Int, what: Int)
    case ouch(id: Int, by: Int, hurt: Double, out: Bool)
    case forfeit(id: Int, n: Int)
    case say(id: Int, what: Int)
    case left(id: Int)
}
extension Message { var loose: Bool { switch self { case .aim, .body: return true; default: return false } } }
public let linkVersion = 3, linkMost = 4

/// One connection to another Mac.
public class Wire {
    public var id = -1, player: Player?; public var got: ((Wire, Message) -> Void)?, closed: ((Wire) -> Void)?, ready: ((Wire) -> Void)?; fileprivate(set) var over = false
    var far: Bool { false }
    public func open() {}
    func shut() {}
    public func send(_ m: Message) {}
    final func end() { guard !over else { return }; over = true; shut(); closed?(self); got = nil; closed = nil; ready = nil }
    public func close() { end() }
    /// Sends one last thing and then hangs up.
    func farewell(_ m: Message) { send(m); DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.end() } }
}
/// A Mac nearby. Messages are JSON, each with its length in front.
final class NearWire: Wire {
    let c: NWConnection
    init(_ c: NWConnection) { self.c = c }
    override func open() {
        c.stateUpdateHandler = { [weak self] s in guard let self else { return }
            switch s { case .ready: self.ready?(self); self.read(); case .failed, .cancelled: self.end(); default: break } }
        c.start(queue: .main)
    }
    override func shut() { c.cancel() }
    override func send(_ m: Message) {
        guard !over, let d = try? JSONEncoder().encode(m) else { return }; var n = UInt32(d.count).bigEndian
        c.send(content: Data(bytes: &n, count: 4) + d, completion: .contentProcessed { [weak self] e in if e != nil { self?.end() } })
    }
    private func read() {
        c.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] d, _, _, e in
            guard let self, !self.over else { return }; guard e == nil, let d, d.count == 4 else { self.end(); return }
            let n = d.reduce(0) { $0 << 8 | Int($1) }; guard n > 0, n < 32768 else { self.end(); return }
            self.c.receive(minimumIncompleteLength: n, maximumLength: n) { [weak self] d, _, _, e in
                guard let self, !self.over else { return }; guard e == nil, let d, d.count == n, let m = try? JSONDecoder().decode(Message.self, from: d) else { self.end(); return }
                self.got?(self, m); self.read()
            }
        }
    }
}

/// Playing with other Macs. Ones nearby are found by themselves. Anyone else joins with a code, over the internet.
public final class Link {
    public enum Role { case none, host, guest }
    public private(set) var role = Role.none, me = 0, players: [Player] = [], setup = Setup(), port: UInt16 = 0
    public private(set) var games: [(name: String, end: NWEndpoint)] = []
    public private(set) var trouble: String?
    /// Everything that matters to the game. Called on the main queue.
    public var heard: ((Message) -> Void)?, changed: (() -> Void)?, lost: ((String) -> Void)?
    /// The code of the game being hosted, once it can be used.
    public private(set) var code: String?, codeTrouble = false
    private var relay: Relay?, search = 0
    /// Whether any of it goes over the internet, where fewer messages is better.
    public var far: Bool { up?.far ?? wires.contains { $0.far } }
    private var listener: NWListener?, browser: NWBrowser?, wires: [Wire] = [], up: Wire?, playing = false, nextID = 1, gone = Set<Int>()
    static let kind = "_breakking._tcp"
    public init() {}
    private static func way() -> NWParameters { let t = NWProtocolTCP.Options(); t.noDelay = true; t.enableKeepalive = true; t.keepaliveIdle = 5; t.keepaliveInterval = 3; t.keepaliveCount = 3; t.connectionTimeout = 8; let p = NWParameters(tls: nil, tcp: t); p.includePeerToPeer = true; return p }

    public func stop() { let all = wires; wires = []; all.forEach { $0.close() }; let u = up; up = nil; u?.close(); listener?.cancel(); listener = nil; let r = relay; relay = nil; if r != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { r?.stop() } }; code = nil; codeTrouble = false; search += 1; role = .none; playing = false; gone = []; players = []; port = 0; trouble = nil }
    // MARK: looking for games
    public func look() {
        guard browser == nil else { return }
        let b = NWBrowser(for: .bonjour(type: Self.kind, domain: nil), using: Self.way()); browser = b
        b.browseResultsChangedHandler = { [weak self] r, _ in guard let self else { return }
            self.games = r.compactMap { if case .service(let n, _, _, _) = $0.endpoint { return (Player.clean(n), $0.endpoint) }; return nil }.sorted { $0.0 < $1.0 }; self.changed?() }
        b.stateUpdateHandler = { [weak self] s in switch s { case .failed, .waiting: self?.trouble = "Allow Silent Pool in System Settings > Privacy & Security > Local Network"; self?.changed?(); case .ready: self?.trouble = nil; default: break } }
        b.start(queue: .main)
    }
    public func stopLooking() { browser?.cancel(); browser = nil; games = [] }
    // MARK: hosting
    /// `announce` is off in tests, so that nothing is told to the network.
    public func host(name: String, color: Int, cue: Int = 0, setup: Setup, announce: Bool = true) throws {
        stop(); let p = Self.way(); if !announce { p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any) }
        let l = try NWListener(using: p); let me = Player(id: 0, name: name, color: color, cue: cue); if announce { l.service = .init(name: me.name, type: Self.kind) }
        listener = l; role = .host; self.me = 0; players = [me]; self.setup = setup; nextID = 1
        l.stateUpdateHandler = { [weak self, weak l] s in guard let self else { return }; switch s { case .ready: self.port = l?.port?.rawValue ?? 0; self.changed?(); case .failed(let e): self.stop(); self.lost?("Could not host: \(e.localizedDescription)"); default: break } }
        l.newConnectionHandler = { [weak self] c in self?.joined(NearWire(c)) }
        l.start(queue: .main); if announce { openCode() }; changed?()
    }
    /// Makes a code for this game. Tries each message service until one answers.
    public func openCode() { openCode(Int.random(in: 0..<Relay.services.count), left: Relay.services.count) }
    private func openCode(_ n: Int, left: Int) {
        guard role == .host else { return }; guard left > 0 else { codeTrouble = true; changed?(); let s = search; DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in if let self, self.search == s, self.code == nil { self.openCode() } }; return }
        let c = Relay.newCode(service: n), r = Relay(c, host: true); relay = r; r.joined = { [weak self] w in self?.joined(w) }
        r.up = { [weak self, weak r] in guard let self, let r, self.relay === r, self.code != c else { return }; self.code = c; self.codeTrouble = false; self.changed?() }; r.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 7) { [weak self, weak r] in guard let self, let r, self.relay === r, self.code == nil else { return }; r.stop(); self.openCode((n + 1) % Relay.services.count, left: left - 1) }
    }
    private func joined(_ w: Wire) {
        guard wires.count < 16 else { w.close(); return }
        wires.append(w); w.got = { [weak self] w, m in self?.fromGuest(w, m) }; w.closed = { [weak self] w in self?.gone(w) }; w.open()
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { if w.player == nil { w.close() } }      // never said hello
    }
    private func fromGuest(_ w: Wire, _ m: Message) {
        guard let p = w.player else {
            guard case .hello(let v, let name, let color, let cue) = m else { w.close(); return }
            if v != linkVersion { w.farewell(.refused("The two Macs have different versions of Silent Pool")); return }
            if playing { w.farewell(.refused("That game has already started")); return }
            if players.count >= linkMost { w.farewell(.refused("That game is full")); return }
            // Everyone gets their own colour and a name that is not taken.
            var q = Player(id: nextID, name: name, color: color, owner: nextID, cue: cue); nextID += 1; if players.contains(where: { $0.color == q.color }) { q.color = (0..<8).first { c in !players.contains { $0.color == c } } ?? 0 }
            var n = 2; let base = q.name; while players.contains(where: { $0.name == q.name }) { q.name = "\(base.prefix(11)) \(n)"; n += 1 }
            w.id = q.id; w.player = q; players.append(q); w.send(.welcome(id: q.id)); lobby(); return
        }
        // A guest may only speak for itself.
        switch m {
        case .aim(let id, _, let a, let d, let x, let y): guard id == p.id, a.isFinite, d.isFinite, x.isFinite, y.isFinite else { return }
        case .shot(let id, _, let s, let o): guard id == p.id, s.sane, o.sane else { return }
        case .body(let id, let x, let y, let f, _): guard id == p.id, x.isFinite, y.isFinite, f.isFinite else { return }
        case .toss(let id, let a, let v, let k): guard id == p.id, simd_length(a) < 20, simd_length(v) < 40, (0..<8).contains(k) else { return }
        case .smack(let id, _, let k), .use(let id, let k): guard id == p.id, (0..<8).contains(k) else { return }
        case .forfeit(let id, _): guard id == p.id else { return }
        case .ouch(let id, _, let h, _): guard id == p.id, h.isFinite else { return }
        case .say(let id, _): guard id == p.id else { return }
        default: return
        }
        spread(m, but: w); heard?(m)
    }
    private func gone(_ w: Wire) {
        wires.removeAll { $0 === w }; guard let p = w.player else { return }
        if playing { gone.insert(p.id); tell(.left(id: p.id)); heard?(.left(id: p.id)) } else { players.removeAll { $0.id == p.id }; lobby() }
    }
    private func tell(_ m: Message) { spread(m, but: nil) }
    /// A moving cue goes to everybody far away in one message. All the rest is sent to each and checked.
    private func spread(_ m: Message, but x: Wire?) {
        var shout = false; for w in wires where w.player != nil { if m.loose, w.far { shout = shout || w !== x } else if w !== x { w.send(m) } }; if shout { relay?.shout(m) }
    }
    private func lobby() { tell(.lobby(players, setup)); changed?() }
    public func change(_ s: Setup) { guard role == .host, !playing, s != setup else { return }; setup = s; lobby() }
    /// Bots of the host sit in the lobby like anybody else.
    public func addBot(_ level: Int) { guard role == .host, !playing, players.count < linkMost else { return }; players.append(Player(id: nextID, name: Bot.names[level] + " Bot", color: (0..<8).first { c in !players.contains { $0.color == c } } ?? 0, bot: level, cue: (level * 3 + nextID) % 8)); nextID += 1; lobby() }
    public func dropBot() { guard role == .host, !playing, let i = players.lastIndex(where: { $0.bot != nil }) else { return }; players.remove(at: i); lobby() }
    public var canStart: Bool { role == .host && setup.valid && setup.mode.seats.contains(players.count) }
    public func start() { guard canStart else { return }; playing = true; setup.seed = Int.random(in: 1...999_999); let m = Message.start(players, setup); tell(m); heard?(m) }
    /// Back to the lobby after a round, so others can join again.
    public func again() { guard role == .host else { return }; playing = false; players.removeAll { gone.contains($0.id) }; gone = []; lobby() }
    // MARK: joining
    public func join(_ e: NWEndpoint, name: String, color: Int, cue: Int = 0) {
        stop(); enter(NearWire(NWConnection(to: e, using: Self.way())), name: name, color: color, cue: cue, wait: 9, lost: "Could not reach that game")
    }
    /// Joins a game anywhere with its code.
    public func join(code: String, name: String, color: Int, cue: Int = 0) {
        stop(); guard let c = Relay.clean(code) else { lost?("A code has \(Relay.size) letters and numbers"); return }
        let r = Relay(c, host: false); relay = r; enter(r.guest(), name: name, color: color, cue: cue, wait: 14, lost: "No game found with the code \(c)"); r.start()
    }
    private func enter(_ w: Wire, name: String, color: Int, cue: Int, wait: Double, lost none: String) {
        up = w; role = .guest; changed?()
        w.ready = { $0.send(.hello(version: linkVersion, name: name, color: color, cue: cue)) }
        w.closed = { [weak self] w in guard let self, self.up === w else { return }; let was = !self.players.isEmpty; self.stop(); self.lost?(was ? "The host has left" : none) }
        w.got = { [weak self] _, m in guard let self else { return }
            switch m {
            case .welcome(let id): self.me = id
            case .refused(let why): self.up = nil; w.close(); self.stop(); self.lost?(String(why.prefix(80)))
            case .lobby(let p, let s): guard s.valid, p.count <= linkMost else { w.close(); return }; self.players = p.map { Player(id: $0.id, name: $0.name, color: $0.color, bot: $0.bot, owner: $0.owner, cue: $0.cue) }; self.setup = s; self.changed?(); self.heard?(m)
            case .start(let p, let s): guard s.valid, p.count <= linkMost, p.contains(where: { $0.id == self.me }) else { w.close(); return }; self.players = p.map { Player(id: $0.id, name: $0.name, color: $0.color, bot: $0.bot, owner: $0.owner, cue: $0.cue) }; self.setup = s; self.heard?(.start(self.players, s))
            case .left: self.heard?(m)
            case .aim(let id, _, let a, let d, let x, let y): if id != self.me && a.isFinite && d.isFinite && x.isFinite && y.isFinite { self.heard?(m) }
            case .shot(_, _, let s, let o): if s.sane && o.sane { self.heard?(m) }
            case .body(let id, let x, let y, let f, _): if id != self.me && x.isFinite && y.isFinite && f.isFinite { self.heard?(m) }
            case .smack(_, _, let k), .use(_, let k): if (0..<8).contains(k) { self.heard?(m) }
            case .toss(_, let a, let v, let k): if simd_length(a) < 20 && simd_length(v) < 40 && (0..<8).contains(k) { self.heard?(m) }
            default: self.heard?(m)
            } }
        w.open(); DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in guard let self, self.up === w, self.players.isEmpty else { return }; w.close() }
    }
    /// Tells everyone else what happened here.
    public func send(_ m: Message) { if role == .host { tell(m) } else { up?.send(m) } }
}
extension Link { public static let codeSize = Relay.size
    public static func local(_ port: UInt16) -> NWEndpoint { .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!) } }
