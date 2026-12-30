import Foundation
import simd

public enum Mode: Int, Codable, CaseIterable, Sendable { case golf, eight, nine, cut
    public var name: String { ["Pool Golf", "8-Ball", "9-Ball", "Cutthroat"][rawValue] }
    public var about: String { ["Clear each trick table in as few shots as you can", "Clear your balls, then sink the 8", "Hit the lowest ball first, sink the 9", "Three players. Keep your five balls alive"][rawValue] }
    /// How many can play, bots included.
    public var seats: [Int] { [[1, 2, 3, 4], [2, 4], [2, 3, 4], [3]][rawValue] }
    public var counts: [Int] { self == .golf ? [3, 9, 18] : [1, 2, 3, 5] }
}
public struct Player: Codable, Equatable, Identifiable, Sendable { public var id: Int, name: String, color: Int, bot: Int?, owner = 0, cue = 0
    public init(id: Int, name: String, color: Int, bot: Int? = nil, owner: Int = 0, cue: Int = 0) { self.id = id; self.name = Self.clean(name); self.color = min(max(color, 0), 7); self.bot = bot.map { min(max($0, 0), Bot.names.count - 1) }; self.owner = owner; self.cue = min(max(cue, 0), 7) }
    public static func clean(_ s: String) -> String { let t = String(s.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) && $0.properties.generalCategory != .format }).trimmingCharacters(in: .whitespaces); return t.isEmpty ? "Player" : String(t.prefix(12)) }
}
public struct Setup: Codable, Equatable, Sendable { public var mode = Mode.eight, count = 1, room = 0, seed = 1, chaos = false
    public init() {}
    public var valid: Bool { mode.counts.contains(count) && (0..<4).contains(room) }
}

/// How somebody has played so far.
public struct Stat: Equatable, Sendable { public var shots = 0, made = 0, potted = 0, fouls = 0, best = 0; public init() {} }

/// One table of Pool Golf.
public struct Hole: Sendable { public let name: String, par: Int, cue: V2, balls: [V2], posts: [V2]
    init(_ n: String, _ par: Int, _ cue: (Double, Double), _ b: [(Double, Double)], posts: [(Double, Double)] = []) { name = n; self.par = par; self.cue = V2(cue.0, cue.1); balls = b.map { V2($0.0, $0.1) }; self.posts = posts.map { V2($0.0, $0.1) } }
    static func rack(_ rows: [Int], _ x: Double = Table.foot) -> [(Double, Double)] { let s = 2 * Table.R + 0.0003; return rows.enumerated().flatMap { r, n in (0..<n).map { (x + Double(r) * s * 0.8661, (Double($0) - Double(n - 1) / 2) * s) } } }
    static func ring(_ n: Int, _ r: Double, _ x: Double) -> [(Double, Double)] { (0..<n).map { let a = Double($0) / Double(n) * 2 * .pi + 0.3; return (x + cos(a) * r, sin(a) * r) } }
    /// Pars come from bots playing them all (`SelfTest golf`).
    public static let all: [Hole] = [
        Hole("The Handshake", 1, (0.15, 0.10), [(0.78, 0.38)]),
        Hole("Twin Peaks", 3, (-0.5, 0), [(0.62, 0.32), (0.62, -0.32)], posts: [(0.25, 0)]),
        Hole("Little Crown", 4, (-0.8, 0.1), rack([1, 2])),
        Hole("Side Door", 1, (-0.45, -0.32), [(-0.06, 0.36)]),
        Hole("The Gate", 3, (-0.75, 0.0), [(0.95, 0.42), (0.35, 0)], posts: [(0.0, 0.12), (0.0, -0.12)]),
        Hole("Low Rail", 4, (-0.7, 0.25), [(0.3, -0.60), (0.7, -0.60), (1.05, -0.60)]),
        Hole("Long Haul", 2, (-0.55, -0.15), [(0.85, 0.40)]),
        Hole("Pinball", 4, (-0.95, 0), [(0.9, 0), (0.55, 0.42), (0.55, -0.42)], posts: [(0.1, 0), (0.35, 0.2), (0.35, -0.2)]),
        Hole("Diamond Heist", 10, (-0.8, 0), rack([1, 2, 3, 2, 1])),
        Hole("Knock Knock", 3, (0.35, 0.02), [(0.78, 0.28), (1.10, 0.51)]),
        Hole("Four Corners", 5, (0, 0), [(1.02, 0.45), (1.02, -0.45), (-1.02, 0.45), (-1.02, -0.45)]),
        Hole("The Fence", 5, (-0.8, 0.2), [(0, -0.36), (0, -0.12), (0, 0.12), (0, 0.36)]),
        Hole("Hide and Seek", 3, (-0.7, -0.45), [(0.95, 0.35), (0.95, -0.35)], posts: [(0.55, 0.12), (0.55, -0.12), (-0.1, -0.2)]),
        Hole("Snowman", 5, (-0.9, 0), [(0.2, 0), (0.45, 0), (0.7, 0), (0.95, 0)]),
        Hole("Merry-Go-Round", 7, (0, 0), ring(6, 0.38, 0)),
        Hole("Keyhole", 3, (-0.2, 0.2), [(0.75, 0.33), (-0.85, -0.33)], posts: [(0.95, 0.30), (-0.45, -0.05)]),
        Hole("Pyramid", 8, (-0.8, 0), rack([1, 2, 3])),
        Hole("King's Ransom", 12, (-0.85, 0), rack([1, 2, 3, 4]), posts: [(0.1, 0.35), (0.1, -0.35)]),
    ]
    /// Shots over par before the table is picked up.
    public static let mercy = 4
    public static func score(_ d: Int, shots: Int) -> String { shots == 1 ? "HOLE IN ONE!" : d <= -3 ? "ALBATROSS!" : d == -2 ? "EAGLE!" : d == -1 ? "BIRDIE!" : d == 0 ? "PAR" : d == 1 ? "BOGEY" : d == 2 ? "DOUBLE BOGEY" : d >= mercy ? "PICKED UP" : "+\(d)" }
}

/// The whole game apart from the moving balls. The same shots give the same game on every Mac.
public struct Match: Sendable {
    public enum Hand: Sendable { case no, kitchen, anywhere }
    public enum Next: Sendable { case play, table, rack, over }
    public let setup: Setup; public var players: [Player]
    public private(set) var balls: [Ball] = [], turn = 0, hand = Hand.no, shots = 0, next = Next.play, opening = true
    /// 8-ball: 0 is undecided, 1 solids, 2 stripes, for each side. Racks won, for each side.
    public private(set) var suit = [0, 0], wins: [Int], rack = 0, winner: Int?
    /// Pool Golf: strokes for each player on each hole. 0 is not played yet.
    public private(set) var card: [[Int]], hole = 0, strokes = 0
    public private(set) var run = 0, stats: [Stat]; private var fouled = false

    public init(_ s: Setup, _ p: [Player]) {
        setup = s; players = p; stats = Array(repeating: Stat(), count: p.count); wins = Array(repeating: 0, count: p.count); card = Array(repeating: Array(repeating: 0, count: s.count), count: p.count); deal(); if s.mode != .golf, !p.isEmpty { turn = s.seed / 7 % p.count }      // who breaks first is luck
    }
    public var layout: Hole? { setup.mode == .golf ? Hole.all[course[hole]] : nil }
    public var posts: [V2] { layout?.posts ?? [] }
    /// Which tables a round has. A short round starts somewhere different each time.
    public var course: [Int] { setup.count == 18 ? Array(0..<18) : setup.count == 9 ? Array((setup.seed % 2) * 9..<(setup.seed % 2) * 9 + 9) : { let k = setup.seed % 6 * 3; return [k, k + 1, k + 2] }() }
    public func side(_ p: Int) -> Int { setup.mode == .eight ? p % 2 : p }
    public func toPar(_ p: Int) -> Int { card[p].enumerated().reduce(0) { $0 + ($1.element > 0 ? $1.element - Hole.all[course[$1.offset]].par : 0) } }
    public func suitBalls(_ k: Int) -> ClosedRange<Int> { k == 1 ? 1...7 : 9...15 }
    public func own(_ p: Int) -> ClosedRange<Int> { (p * 5 + 1)...(p * 5 + 5) }
    public func left(_ r: ClosedRange<Int>) -> Int { r.filter { balls[$0].state == .on }.count }
    public func alive(_ p: Int) -> Bool { setup.mode != .cut || left(own(p)) > 0 }
    /// Balls this player may hit first, or wants to sink.
    public var targets: [Int] {
        let on = (1..<16).filter { balls[$0].state == .on }
        switch setup.mode { case .golf: return on; case .nine: return Array(on.prefix(1)); case .cut: return on.filter { !own(turn).contains($0) }
        case .eight: let k = suit[side(turn)]; if k == 0 { return on.filter { $0 != 8 } }; let mine = on.filter { suitBalls(k).contains($0) }; return mine.isEmpty ? [8] : mine }
    }

    private mutating func deal() {
        next = .play; strokes = 0; run = 0; balls = (0..<16).map { _ in Ball(V2(), .down) }; var r = RNG(setup.seed &* 31 &+ rack &* 7 &+ 5)
        func put(_ n: Int, _ p: V2) { balls[n] = Ball(p + V2(r.next(-1, 1), r.next(-1, 1)) * 0.00005) }
        if let h = layout { opening = false; hand = .no; put(0, h.cue); for (i, p) in h.balls.enumerated() { put(i + 1, p) }; return }
        opening = true; hand = .kitchen; suit = [0, 0]; put(0, V2(Table.head, 0)); let cells = Hole.rack(setup.mode == .nine ? [1, 2, 3, 2, 1] : [1, 2, 3, 4, 5]).map { V2($0.0, $0.1) }
        if setup.mode == .nine { var l = Array(2...8); r.shuffle(&l); l.insert(1, at: 0); l.insert(9, at: 4); for (i, n) in l.enumerated() { put(n, cells[i]) } }
        else { var a = Array(1...7), b = Array(9...15); r.shuffle(&a); r.shuffle(&b); var l = Array(repeating: 0, count: 15); l[4] = 8; l[0] = a.removeLast(); l[10] = a.removeLast(); l[14] = b.removeLast(); var rest = a + b; r.shuffle(&rest); for i in l.indices where l[i] == 0 { l[i] = rest.removeLast() }; for (i, n) in l.enumerated() { put(n, cells[i]) } }
    }
    /// Whether the cue ball may be put here.
    public func free(_ p: V2) -> Bool {
        Table.inside(p) && (hand != .kitchen || p.x <= Table.head + 1e-9) && !balls.enumerated().contains { $0.offset > 0 && $0.element.state == .on && simd_distance($0.element.p, p) < 2 * Table.R + 0.001 } && !posts.contains { simd_distance($0, p) < Table.R + Sim.postR + 0.001 }
    }
    /// The nearest place the cue ball may be put.
    public func nearest(_ q: V2) -> V2 {
        let p = V2(clamp(q.x, -Table.halfL + Table.R, hand == .kitchen ? Table.head : Table.halfL - Table.R), clamp(q.y, -Table.halfW + Table.R, Table.halfW - Table.R)); if free(p) { return p }
        for r in stride(from: 0.004, to: 0.8, by: 0.004) { for k in 0..<24 { let c = p + way(Double(k) * .pi / 12) * r; if free(c) { return c } } }; return p
    }
    private mutating func spot(_ n: Int) { let h = hand; hand = .anywhere; var p = V2(Table.foot, 0); while !free(p) && p.x < Table.halfL - Table.R - 0.003 { p.x += 0.002 }; while !free(p) && p.x > -1.2 { p.x -= 0.002 }; hand = h; balls[n] = Ball(p) }
    /// Takes the shot, if the rules allow it now.
    public func allows(_ s: Shot) -> Bool { next == .play && s.sane && (hand == .no ? simd_distance(s.cue, balls[0].p) < 0.001 : free(s.cue)) }

    /// Works out what a shot meant. Gives the words to shout.
    public mutating func apply(_ o: Outcome) -> [String] {
        let who = turn; fouled = false; let say = judge(o); stats[who].shots += 1; if fouled { stats[who].fouls += 1; streak = 0; return say }
        let good = o.potted.filter { n in n > 0 && (setup.mode == .cut ? !own(who).contains(n) : setup.mode != .eight || n == 8 && winner != nil || n != 8 && (suit[side(who)] == 0 || suitBalls(suit[side(who)]).contains(n))) }.count
        streak = good > 0 ? (turn == who || next != .play ? streak : 0) + good : 0; stats[who].potted += good; if good > 0 { stats[who].made += 1 }; stats[who].best = max(stats[who].best, streak); if turn != who || next != .play { streak = 0 }; return say
    }
    private var streak = 0
    private mutating func judge(_ o: Outcome) -> [String] {
        shots += 1; var say: [String] = []; let was = balls, aim = targets, all = (0..<16).filter { was[$0].state == .on }, open = opening; opening = false
        for i in all { balls[i] = Ball(o.at[i], o.on[i] ? .on : .down) }
        let sunk = o.potted.filter { $0 > 0 }; run = sunk.isEmpty ? 0 : run + sunk.count
        func pots() { if sunk.count >= 3 { say.append("\(sunk.count) AT ONCE!") } else if sunk.count == 2 { say.append("DOUBLE!") } else if sunk.count == 1, !open, o.banks > 0 { say.append("KICK SHOT!") } else if run >= 3 && !sunk.isEmpty { say.append("\(run) IN A ROW!") } }
        if setup.mode == .golf {
            strokes += 1; hand = .no; let h = layout!; pots(); if o.scratch { fouled = true; strokes += 1; hand = .anywhere; balls[0] = Ball(nearest(h.cue)); say.append("SCRATCH  +1") }
            let clear = !(1..<16).contains { balls[$0].state == .on }, most = h.par + Hole.mercy
            if clear || strokes >= most { card[turn][hole] = min(strokes, most); say = [clear ? Hole.score(min(strokes, most) - h.par, shots: strokes) : "PICKED UP"]; next = turn + 1 < players.count ? .table : hole + 1 < setup.count ? .rack : .over; if next == .over { let best = players.indices.map(toPar).min()!, top = players.indices.filter { toPar($0) == best }; winner = top.count == 1 ? top[0] : nil } }
            return say
        }
        var foul: String?; if o.scratch { foul = "SCRATCH!" } else if o.first == nil { foul = "NO BALL HIT" } else if !(open && setup.mode != .nine), !aim.contains(o.first!), setup.mode != .cut { foul = "WRONG BALL FIRST" } else if sunk.isEmpty && !o.rail { foul = "NO RAIL" }
        fouled = foul != nil; var again = false; let me = side(turn)
        switch setup.mode {
        case .eight:
            if sunk.contains(8) {
                if open { spot(8); again = foul == nil } else { let won = foul == nil && aim == [8]; if !won { fouled = true }; return [won ? "8-BALL! RACK WON" : "8-BALL SUNK EARLY"] + end(won ? me : 1 - me) }
            }
            if !open, foul == nil, suit[me] == 0, let f = sunk.first(where: { $0 != 8 }) { suit[me] = f < 8 ? 1 : 2; suit[1 - me] = 3 - suit[me]; say.append(f < 8 ? "SOLIDS" : "STRIPES") }
            again = again || (open ? !sunk.isEmpty : sunk.contains { $0 != 8 && suit[me] != 0 && suitBalls(suit[me]).contains($0) })
        case .nine: if sunk.contains(9) { if foul == nil { return [open ? "9 ON THE BREAK!" : o.first == 9 ? "9-BALL! RACK WON" : "COMBO ON THE 9!"] + end(turn) }; spot(9) }; again = !sunk.isEmpty
        case .cut:
            again = open ? !sunk.isEmpty : sunk.contains { !own(turn).contains($0) }; for p in players.indices { let had = own(p).contains { was[$0].state == .on }; if had && !alive(p) { say.append("\(players[p].name.uppercased()) IS OUT") } }
            let still = players.indices.filter(alive); if still.count <= 1 { return say + end(still.first ?? turn) }; if !alive(turn) { again = false }
        case .golf: break
        }
        if foul == nil { pots() }; hand = .no
        if let f = foul { say = [f] + say.filter { $0.hasSuffix("OUT") }; hand = .anywhere; again = false; if o.scratch { balls[0] = Ball(nearest(V2(Table.head, 0))) } }
        if !again { pass() }; return say
    }
    private mutating func pass() { run = 0; repeat { turn = (turn + 1) % players.count } while !alive(turn) }
    private mutating func end(_ w: Int) -> [String] { wins[w] += 1; run = 0; if wins[w] >= setup.count { winner = w; next = .over } else { next = .rack; turn = setup.mode == .eight ? (players.indices.first { side($0) == w && $0 != turn } ?? w) : w }; return [] }
    /// Chaos: whoever was shooting got knocked out. In golf that costs a shot, otherwise the turn.
    /// For pictures: the white ball here, one ball there, and the rest away.
    public mutating func testLay(_ a: V2, _ b: V2) { opening = false; hand = .no; for i in balls.indices { balls[i].state = .down }; balls[0] = Ball(a); if Table.inside(b) { balls[3] = Ball(b) }; balls[11] = Ball(V2(0.3, 0.5)); balls[8] = Ball(V2(-0.5, -0.45)) }
    public mutating func forfeit() -> [String] {
        guard next == .play else { return [] }; shots += 1; run = 0; if setup.mode == .golf { strokes += 1; let most = layout!.par + Hole.mercy; if strokes >= most { card[turn][hole] = most; next = turn + 1 < players.count ? .table : hole + 1 < setup.count ? .rack : .over; if next == .over { let best = players.indices.map(toPar).min()!, top = players.indices.filter { toPar($0) == best }; winner = top.count == 1 ? top[0] : nil }; return ["PICKED UP"] }; return ["KNOCKED OUT  +1"] }
        if !opening { hand = .anywhere }; pass(); return ["KNOCKED OUT!"]
    }
    /// Sets up the next table or rack, once everybody has seen how this one ended.
    public mutating func advance() {
        switch next { case .table: turn += 1; deal(); case .rack: rack += 1; if setup.mode == .golf { hole += 1; turn = 0 }; deal(); default: break }
    }
    /// Somebody left. A bot run by the host plays on for them.
    public mutating func left(owner: Int) { for i in players.indices where players[i].owner == owner && owner != 0 { players[i].owner = 0; players[i].bot = players[i].bot ?? 2 } }
}
