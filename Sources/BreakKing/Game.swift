import AppKit
import simd
import PoolCore

/// Everything the screen says, apart from the picture itself.
struct Board: Equatable {
    struct Seat: Equatable { var name: String, color: Int, score: String, balls: [Int], on: Bool, health: Double, out: Bool, bot: Bool }
    var seats: [Seat] = [], title = "", detail = "", prompt = "", shout = "", shoutID = 0, clock: Int?, duck = false, roaming = false, reticle = false, card: [[Int]] = [], pars: [Int] = [], showCard = false, mine = false, legal: [Int] = [], health = 1.0, stats: [Stat] = [], intro = false, between = false, breaks = "", length = 0, team = false
    /// The balls sunk this rack in the order they dropped, and how many there are to sink.
    var sunk: [Int] = [], rack = 15
}
struct Meter: Equatable { var power = 0.0, draw = 0.0, tip = V2(), show = false }
struct Help: Codable { var line = 2 }

/// One game being played. It knows nothing about windows.
final class Game {
    enum Phase { case intro, aim, roll, show, over }
    let setup: Setup, link: Link?, sound: Sound?, me: Int; var match: Match; let tracker = Stroke(); private(set) var phase = Phase.aim
    private(set) var thinking = false
    var line = 2, buzz: ((NSHapticFeedbackManager.FeedbackPattern) -> Void)?, overhead = false, keys = Set<UInt16>(), duckKey = false
    private(set) var angle = 0.0, tilt = 0.32, tip = V2(), cue = V2(), placing = false, board = Board(), meter = Meter()
    private var sim: Sim?, outcome = Outcome(), clock = 0.0, spin = [simd_quatf](repeating: simd_quatf(angle: 0.3, axis: F3(1, 0, 0)), count: 16), pots: [Double] = [], big = false, time = 0.0, wait = 0.0, hush = 0.0, shouts: [(String, Double)] = [], shoutID = 0, count = 60.0, sentAt = 0.0, bodyAt = 0.0
    private var queue: [(Int, Shot?, Outcome?)] = [], plan: Shot?, planAt = 0.0, rattle = 0.0, far: (angle: Double, draw: Double, cue: V2)?, follow = 0.0, rng = RNG(Int.random(in: 1...1_000_000)), turnID = 0, glow = [Float](repeating: 0, count: 4)
    private var eye = F3(0, 2, 2.5), gaze = F3(), fov: Float = 48, sparks: [(p: F3, v: F3, c: F3, life: Float, s: Float)] = [], shock = 0.0
    // MARK: chaos
    struct Body { var at: F2, face: Float, person = Person(), health = 1.0, dazed = 0.0, out = 0.0, safe = 0.0, cool = 0.0, swing = 0.0, wind = 0.0, bonks = 0, goal = F2(), think = 2.0, pitch: Float = -0.12, stride: Float = 0, seen: F2 }
    private(set) var bodies: [Body] = []; private var tossed: [(p: F3, v: F3, by: Int, life: Float, live: Bool, c: F3)] = []
    var chaos: Bool { setup.chaos }

    init(_ s: Setup, _ p: [Player], sound: Sound?, link: Link? = nil, intro: Bool = false) {
        setup = s; match = Match(s, p); self.sound = sound; self.link = link; me = link?.me ?? 0
        for i in p.indices { let a = Self.seat(i); bodies.append(Body(at: a, face: atan2(-a.y, -a.x), seen: a)); bodies[i].person.color = tints[p[i].color]; bodies[i].person.look = i; bodies[i].goal = a; bodies[i].think = Double(i) + 2 }
        sound?.enter(s.room); if intro { phase = .intro; wait = 3.4; cue = match.balls[0].p; write() } else { ready() }; sound?.play(.rack, 0.8)
    }
    static func seat(_ i: Int) -> F2 { [F2(-1.15, 1.42), F2(1.15, -1.42), F2(1.20, 1.45), F2(-1.20, -1.45)][i % 4] }
    var players: [Player] { match.players }
    var turn: Player { match.players[match.turn] }
    /// Whether the fingers on this Mac are shooting now.
    var mine: Bool { turn.bot == nil && (link == nil || turn.id == me) }
    private func runs(_ p: Player) -> Bool { link == nil || p.owner == me || p.id == me }
    /// The player walking about on this Mac with the trackpad, in Chaos. Only when nobody here is shooting.
    var roamer: Int? { guard chaos, phase != .over, phase != .show else { return nil }; if link != nil { let i = players.firstIndex { $0.id == me }; return i == match.turn && phase == .aim ? nil : (i == match.turn && phase == .roll ? nil : i) }; if mine { return nil }; return players.indices.first { players[$0].bot == nil && $0 != match.turn } }
    /// Others at the same Mac, on the keyboard while somebody shoots: WASD F G, and the arrows with < and >.
    private var keyed: [Int] { guard chaos, link == nil, mine else { return [] }; return Array(players.indices.filter { players[$0].bot == nil && $0 != match.turn }.prefix(2)) }

    // MARK: turns
    private func ready() {
        phase = .aim; sim = nil; plan = nil; thinking = false; planAt = time; far = nil; tip = V2(); tracker.rest(); rattle = 0; turnID += 1; overhead = false; count = link == nil ? 0 : 60
        cue = match.hand == .no ? match.balls[0].p : match.nearest(match.opening ? V2(Table.head, 0) : match.balls[0].state == .on ? match.balls[0].p : V2(Table.head, 0)); placing = match.hand != .no && !match.opening; tracker.placing = placing && mine
        let near = match.targets.map { match.balls[$0].p }.min { simd_distance($0, cue) < simd_distance($1, cue) } ?? V2(1, 0); let d = near - cue; angle = atan2(d.y, d.x)
        if let h = match.layout, match.strokes == 0 { say("\(h.name.uppercased())   PAR \(h.par)", 1.9) } else if match.opening { say(mine && link != nil ? "YOUR BREAK" : "\(turn.name.uppercased()) BREAKS", 1.4) } else if players.count > 1 { say(mine && link != nil ? "YOUR TURN" : "\(turn.name.uppercased())'S TURN", 1.1) }; if chaos { bodies[match.turn].safe = max(bodies[match.turn].safe, 1.5) }
        if turn.bot != nil && runs(turn) { let m = match, l = turn.bot!, s = Int(rng.next() * 1e6), id = turnID; thinking = true; DispatchQueue.global(qos: .userInitiated).async { [weak self] in let t = Bot.shot(m, level: l, seed: s); DispatchQueue.main.async { guard let self, self.turnID == id, self.phase == .aim else { return }; self.thinking = false; self.plan = t; self.planAt = self.time } } }
    }
    private func say(_ s: String, _ sec: Double = 1.4) { shouts.append((s, sec)) }
    private func shoot(_ s: Shot) {
        guard phase == .aim, match.allows(s) else { return }; var q = Sim(match.balls, posts: match.posts); q.strike(s); let o = q.finish(); link?.send(.shot(id: link!.role == .host ? turn.id : me, n: match.shots + 1, s, o)); start(s, o)
    }
    private func start(_ s: Shot, _ o: Outcome) {
        var q = Sim(match.balls, posts: match.posts); q.strike(s); var twin = q; pots = []; while !twin.still && twin.t < 40 { twin.step(); for case .pot in twin.events { pots.append(twin.t) }; twin.events = [] }
        var m = match; _ = m.apply(o); big = m.next != .play && !(m.next != .over && m.setup.mode == .golf && m.players.count > 1 && o.potted.isEmpty) && !o.scratch && !pots.isEmpty; sim = q; outcome = o; clock = 0; phase = .roll; hush = 0; cue = s.cue; angle = s.angle; follow = 0.45; overhead = false; meter.show = false
        sound?.play(.hit, 0.25 + s.speed / 9); if mine { buzz?(.generic) }
    }
    private func land() {
        guard let q = sim else { return }; for i in 0..<16 where q.balls[i].state == .on && !outcome.on[i] { spin[i] = simd_quatf(angle: 0.3, axis: F3(1, 0, 0)) }
        let who = match.turn, words = match.apply(outcome); for w in words { say(w, 1.5) }; sim = nil; after(words, who)
    }
    private func after(_ words: [String], _ who: Int) {
        let good = words.contains { ["HOLE IN ONE!", "ALBATROSS!", "EAGLE!", "BIRDIE!", "8-BALL! RACK WON", "9-BALL! RACK WON", "COMBO ON THE 9!", "9 ON THE BREAK!"].contains($0) }, bad = words.contains { $0.hasPrefix("SCRATCH") || $0 == "8-BALL SUNK EARLY" || $0 == "PICKED UP" }
        if good { sound?.play(.big); sound?.play(.win, 0.7) } else if bad { sound?.play(.aww) } else if words.contains(where: { $0.contains("ROW") || $0.contains("DOUBLE") || $0.contains("AT ONCE") || $0.contains("KICK") || $0 == "PAR" }) { sound?.play(.cheer, 0.8) }
        if match.next == .play { ready() } else { phase = .show; wait = match.next == .over ? 2.6 : setup.mode == .golf ? 2.8 : 3.2; if match.next == .over { sound?.play(.win) } }
    }
    private func next() { if match.next == .over { phase = .over } else { match.advance(); ready(); sound?.play(.rack, 0.7) } }
    /// Moves things along when there is nothing to do but watch.
    func skip() { if phase == .intro { ready() } else if phase == .show, wait < 2.2 { wait = 0 } }
    func click() { if let r = roamer { smack(r) } else if placing && mine && phase == .aim { placing = false; tracker.placing = false; tracker.rest(); sound?.play(.click) } }
    /// Before the break the cue ball can go anywhere behind the line.
    func shift() { if mine, phase == .aim, match.opening { placing.toggle(); tracker.placing = placing; tracker.rest() } }
    /// The tip goes back to the middle of the ball.
    func centre() { tip = V2(); tracker.tip = V2() }
    func heard(_ m: Message) {
        func index(_ id: Int) -> Int? { players.firstIndex { $0.id == id } }
        switch m {
        case .shot(_, let n, let s, let o): queue.append((n, s, o)); case .forfeit(_, let n): queue.append((n, nil, nil))
        case .aim(let id, let n, let a, let d, let x, let y): if n == match.shots + 1, turn.id == id, !runs(turn) { far = (a, d, V2(x, y)) }
        case .left(let id): if let i = index(id) { say("\(players[i].name.uppercased()) LEFT") }; let was = turn.owner; match.left(owner: id); if was == id && phase == .aim { ready() }
        case .body(let id, let x, let y, let f, let p): if let i = index(id), !runs(players[i]) { bodies[i].seen = F2(Float(x), Float(y)); bodies[i].face = Float(f); bodies[i].person.duck = p & 1 == 1 ? 1 : 0; bodies[i].wind = p & 2 == 2 ? 1 : 0 }
        case .toss(let id, let a, let v): if let i = index(id) { fly(i, F3(a), F3(v)) }
        case .smack(let id, let at): if let i = index(id) { bodies[i].swing = 0.35; sound?.play(.whoosh, 0.7); if let j = index(at), runs(players[j]) { hurt(j, by: i, 0.24, push: true) } }
        case .ouch(let id, let by, let h, let out): if let i = index(id), let j = index(by) { struck(i, by: j, h, out) }
        default: break
        }
    }

    // MARK: every frame
    func step(_ dt: Double) {
        time += dt; hush += dt; shock = max(0, shock - dt * 2.2); follow = max(0, follow - dt); for i in glow.indices { glow[i] *= Float(exp(-dt * 5)) }
        if let (n, s, o) = queue.first, n <= match.shots { queue.removeFirst(); _ = (s, o) }
        if let (n, s, o) = queue.first, n == match.shots + 1 { if phase == .intro { ready() }; if phase == .show { next() }; if phase == .aim { queue.removeFirst(); if let s, let o { if match.allows(s) || simd_distance(s.cue, match.balls[0].p) < 0.05 || match.hand != .no { start(s, o) } } else { knocked() } } }
        switch phase {
        case .intro: wait -= dt; if wait <= 0 { ready() }
        case .aim: aim(dt)
        case .roll: roll(dt)
        case .show: wait -= dt; if wait <= 0 { next() }
        case .over: break
        }
        if !shouts.isEmpty { if board.shout != shouts[0].0 { board.shout = shouts[0].0; shoutID += 1; board.shoutID = shoutID }; shouts[0].1 -= dt * (shouts.count > 2 ? 2 : 1); if shouts[0].1 <= 0 { shouts.removeFirst(); board.shout = "" } }
        for i in sparks.indices { sparks[i].p += sparks[i].v * Float(dt); sparks[i].v.y -= 3.5 * Float(dt); sparks[i].life -= Float(dt) }; sparks.removeAll { $0.life <= 0 }
        people(dt); camera(Float(dt)); write()
    }
    private func aim(_ dt: Double) {
        if mine {
            if link != nil { count -= dt; if count <= 0 { count = 60; let m = match; let s = Bot.shot(m, level: 0, seed: Int(time * 1000)); cue = s.cue; shoot(s); return } }
            let t = tracker; if placing { let s = t.slid; t.slid = V2(); let f = way(angle), r = V2(-f.y, f.x), up = overhead ? V2(0, -1) : f, across = overhead ? V2(1, 0) : r; let k = 0.0085; let q = cue + (up * s.y + across * s.x) * k; if s != V2() { cue = match.free(V2(clamp(q.x, -1.24, 1.24), clamp(q.y, -0.606, 0.606))) ? q : match.nearest(q) } }
            var turn = t.turn; t.turn = 0; if keyed.isEmpty { if keys.contains(123) { turn -= dt * 0.35 }; if keys.contains(124) { turn += dt * 0.35 } }; angle += turn; tilt = clamp(tilt + t.tilt * 0.012, 0, 1); t.tilt = 0
            if t.tip != V2() { tip += t.tip * 0.022; t.tip = V2(); let l = simd_length(tip); if l > Shot.edge { tip *= Shot.edge / l } }
            let b = bodies[match.turn]; if b.dazed > 0 { angle += sin(time * 5) * 0.06 * dt * b.dazed }
            if let h = t.hit { t.hit = nil; if !placing { shoot(Shot(angle: angle + h.bent * 0.0011, speed: Shot.speed(h.power), side: tip.x, top: tip.y, cue: cue)); return } }
            meter = Meter(power: t.power, draw: t.draw, tip: tip, show: !placing)
            if link != nil, time - sentAt > (link!.far ? 0.2 : 0.05) { sentAt = time; link!.send(.aim(id: me, n: match.shots + 1, angle: angle, draw: t.draw, x: cue.x, y: cue.y)) }
        } else if runs(self.turn) {
            guard let p = plan else { return }; let u = time - planAt - (chaos ? 2.6 : 0); cue += (p.cue - cue) * min(1, dt * 6); var d = (p.angle - angle).truncatingRemainder(dividingBy: 2 * .pi); if d > .pi { d -= 2 * .pi }; if d < -.pi { d += 2 * .pi }; angle += d * min(1, dt * 4.5); let pull = pow(p.speed / Shot.fastest, 0.5); meter.draw = u < 1.1 ? 0 : u < 1.9 ? pull * smooth(1.1, 1.9, u) : pull * (1 - smooth(1.95, 2.05, u))
            if link != nil, link!.role == .host, time - sentAt > (link!.far ? 0.25 : 0.05) { sentAt = time; link!.send(.aim(id: self.turn.id, n: match.shots + 1, angle: angle, draw: meter.draw, x: cue.x, y: cue.y)) }
            if u > 2.05 { var s = p; s.angle += rng.next(-1, 1) * rattle; shoot(s) }
        } else if let f = far { cue += (f.cue - cue) * min(1, dt * 10); var d = (f.angle - angle).truncatingRemainder(dividingBy: 2 * .pi); if d > .pi { d -= 2 * .pi }; if d < -.pi { d += 2 * .pi }; angle += d * min(1, dt * 9); meter.draw += (f.draw - meter.draw) * min(1, dt * 12) }
    }
    private func roll(_ dt: Double) {
        guard var q = sim else { return }; var speed = 1.0, top = 0.0; for b in q.balls where b.state != .down { top = max(top, simd_length(b.v)) }
        // The deciding ball drops in slow motion. The last slow rolling goes a little faster.
        if big, let l = pots.last, clock > l - 0.55, clock < l + 0.10 { speed = 0.22 } else if clock > (pots.last ?? 0) + 0.3 && top < 0.22 && clock > 1.5 { speed = 1.9 }
        let gone = dt * speed; clock += gone; while q.t < clock && !q.still { q.step() }
        for e in q.events { switch e { case .click(let v, _): sound?.play(.knock, pow(v / 5, 0.8)); case .rail(let v, _): sound?.play(.thud, v / 5); case .post(let v, let k): sound?.play(.post, v / 4); if k < 4 { glow[k] = 1 }; case .pot(let n, let k, let v): sound?.play(.pocket, 0.5 + v / 5); buzz?(.levelChange); let c = Table.pockets[k].c; for _ in 0..<26 { let a = rng.next(0, 6.283), s = rng.next(0.15, 0.7); sparks.append((F3(Float(c.x), 0.03, Float(c.y)), F3(Float(cos(a) * s), Float(rng.next(0.5, 1.6)), Float(sin(a) * s)), n == 0 ? F3(1, 0.2, 0.15) : mix3(ballColors[n], F3(1, 0.8, 0.4), 0.45), Float(rng.next(0.35, 0.8)), Float(rng.next(0.004, 0.010)))) } } }; q.events = []
        for i in 0..<16 where q.balls[i].state != .down { let w = F3(Float(q.balls[i].w.x), q.balls[i].state == .falling ? 0 : Float(q.balls[i].w.y), Float(q.balls[i].w.z)), l = simd_length(w); if l > 0.01 { spin[i] = simd_normalize(simd_quatf(angle: l * Float(gone), axis: w / l) * spin[i]) } }
        sim = q; if !q.still { hush = 0 } else if hush > (pots.isEmpty ? 0.25 : 0.6) { land() }
    }

    // MARK: people
    private func stance() -> (F2, Float) { let d = way(angle), b = -d; let sx = abs(b.x) > 1e-6 ? ((b.x > 0 ? 1.0 : -1) * (Table.halfL + 0.40) - cue.x) / b.x : 9, sy = abs(b.y) > 1e-6 ? ((b.y > 0 ? 1.0 : -1) * (Table.halfW + 0.40) - cue.y) / b.y : 9; let s = max(min(sx, sy), 0.95), p = cue + b * s + V2(-d.y, d.x) * -0.16; return (F2(Float(p.x), Float(p.y)), Float(angle)) }
    /// Keeps somebody inside the room and out of the table and the bar.
    private func fit(_ p: F2) -> F2 { var q = F2(min(max(p.x, -3.8), 3.8), min(max(p.y, -2.3), 3.0)); let w = Float(Table.halfL) + 0.42, h = Float(Table.halfW) + 0.42; if abs(q.x) < w && abs(q.y) < h { if w - abs(q.x) < h - abs(q.y) { q.x = q.x < 0 ? -w : w } else { q.y = q.y < 0 ? -h : h } }; return q }
    private func people(_ dt: Double) {
        let t = Float(dt), busy = phase == .aim || phase == .roll, r = roamer
        for i in bodies.indices {
            var b = bodies[i]; let was = b.at, shooting = busy && i == match.turn && b.out <= 0, own = runs(players[i]); b.safe = max(0, b.safe - dt); b.cool = max(0, b.cool - dt); b.swing = max(0, b.swing - dt); b.dazed = max(0, b.dazed - dt); if b.out > 0 { b.out -= dt; if b.out <= 0 { b.health = 1; b.safe = 3 } } else { b.health = min(1, b.health + dt * 0.012) }
            if shooting { let (p, f) = stance(); let k = min(1, t * 7); b.at += (p - b.at) * k; b.face = turnTo(b.face, f, k); b.seen = b.at; b.pitch = -0.12
            } else if !chaos { let s = Self.seat(i), clash = simd_distance(s, stance().0) < 0.7; let g = clash ? F2(s.x * 1.5, s.y * 1.25) : s; walk(&b, to: g, 1.3, t); if simd_distance(b.at, g) < 0.05 { b.face = turnTo(b.face, atan2(-b.at.y, -b.at.x * 0.4), min(1, t * 4)) }
            } else if !own { b.at += (b.seen - b.at) * min(1, t * 9)
            } else if b.out > 0 { b.wind = 0
            } else if i == r {      // the trackpad: two fingers look, pull and push throws
                b.face += Float(tracker.turn) * 2.2; tracker.turn = 0; b.pitch = min(max(b.pitch + Float(tracker.tilt) * 0.008, -0.9), 0.6); tracker.tilt = 0; tracker.tip = V2(); tracker.placing = false; b.wind = min(tracker.draw, 1); b.person.duck = duckKey ? 1 : 0
                let f = F2(cos(b.face), sin(b.face)), s = F2(-f.y, f.x); var v = F2(); if keys.contains(13) || keys.contains(126) { v += f }; if keys.contains(1) || keys.contains(125) { v -= f }; if keys.contains(2) { v += s }; if keys.contains(0) { v -= s }; if keys.contains(123) { b.face -= 2.2 * t }; if keys.contains(124) { b.face += 2.2 * t }; if simd_length(v) > 0.01 { b.at = fit(b.at + simd_normalize(v) * (duckKey ? 1.2 : 2.5) * t) }; bodies[i] = b
                if let h = tracker.hit { tracker.hit = nil; throwBall(i, power: h.power) }; b = bodies[i]
            } else if let k = keyed.firstIndex(of: i) {     // sharing the keyboard: move as seen on screen, always facing the shooter
                let c: [UInt16] = k == 0 ? [13, 1, 0, 2] : [126, 125, 123, 124], f3 = gaze - eye, f = simd_normalize(F2(f3.x, f3.z) + F2(1e-5, 0)), s = F2(-f.y, f.x); var v = F2(); if keys.contains(c[0]) { v += f }; if keys.contains(c[1]) { v -= f }; if keys.contains(c[2]) { v -= s }; if keys.contains(c[3]) { v += s }; if simd_length(v) > 0.01 { b.at = fit(b.at + simd_normalize(v) * 2.3 * t) }; let d = bodies[match.turn].at - b.at; b.face = atan2(d.y, d.x); b.wind = b.cool > 0 ? 0 : 0.25
            } else if busy { bot(i, &b, dt) }
            let gone = simd_distance(was, b.at); b.stride += gone * 0.55; var p = b.person; p.at = b.at; p.face = b.face; p.stride = b.stride; p.walking += ((shooting ? 0 : min(gone / max(t, 0.001) / 1.4, 1)) - p.walking) * min(1, t * 10); p.lean += ((shooting && phase == .aim ? 1 : 0) - p.lean) * min(1, t * 7); p.wind += (Float(b.wind) - p.wind) * min(1, t * 18); p.swing = b.swing > 0 ? sin(Float(b.swing / 0.35) * .pi) : 0; p.dazed = Float(min(b.dazed, 1)); p.down += ((b.out > 0 ? 1 : 0) - p.down) * min(1, t * 9); if shooting && i != r { p.duck += ((mine && duckKey ? 1 : 0) - p.duck) * min(1, t * 14) }; p.holds = chaos && !shooting && b.cool <= 0 && b.wind > 0.12; b.person = p; bodies[i] = b
        }
        guard chaos else { return }; missiles(t)
        if let l = link, time - bodyAt > (l.far ? 0.2 : 0.06) { bodyAt = time; for i in players.indices where runs(players[i]) && (busy && i != match.turn) { let b = bodies[i]; l.send(.body(id: players[i].id, x: Double(b.at.x), y: Double(b.at.y), face: Double(b.face), pose: (b.person.duck > 0.5 ? 1 : 0) | (b.wind > 0.2 ? 2 : 0))) } }
    }
    private func turnTo(_ a: Float, _ b: Float, _ k: Float) -> Float { var d = (b - a).truncatingRemainder(dividingBy: 2 * .pi); if d > .pi { d -= 2 * .pi }; if d < -.pi { d += 2 * .pi }; return a + d * k }
    private func walk(_ b: inout Body, to g: F2, _ v: Float, _ t: Float) {
        let d = g - b.at, l = simd_length(d); guard l > 0.02 else { return }; var dir = d / l; let q = b.at + dir * min(l, v * t), f = fit(q)
        // Round the table, not through it.
        if simd_distance(q, f) > 0.0005 { let long = abs(b.at.y) > abs(b.at.x) * 0.72; dir = long ? F2((abs(b.at.x) < 0.3 ? (d.x >= 0 ? 1 : -1) : (b.at.x > 0 ? 1 : -1)), 0) : F2(0, d.y >= 0 ? 1 : -1); b.at = fit(b.at + dir * v * t) } else { b.at = f }; b.face = turnTo(b.face, atan2(dir.y, dir.x), min(1, t * 8))
    }
    /// Bots wander about, throw things at whoever is shooting, and take a swing when they are near.
    private func bot(_ i: Int, _ b: inout Body, _ dt: Double) {
        let level = players[i].bot ?? 1, prey = i == match.turn ? nil : bodies[match.turn].out <= 0 && phase == .aim ? match.turn : nil; b.think -= dt
        if simd_distance(b.at, b.goal) > 0.15 { walk(&b, to: b.goal, 1.7, Float(dt)) } else if let p = prey { let d = bodies[p].at - b.at; b.face = turnTo(b.face, atan2(d.y, d.x), Float(min(1, dt * 7))) }
        b.wind = prey != nil && b.think < 0.6 && b.cool <= 0 ? 1 - max(b.think, 0) / 0.6 : 0; if b.think > 0 { return }
        b.think = rng.next(5.5, 11) - Double(level) * 1.2; guard let p = prey else { b.goal = fit(F2(Float(rng.next(-3, 3)), Float(rng.next(-2.2, 2.6)))); return }
        if simd_distance(b.at, bodies[p].at) < 1.0 { bodies[i] = b; smack(i); b = bodies[i] } else { bodies[i] = b; throwBall(i, power: 0.7, at: p); b = bodies[i] }
        let near = rng.next() < 0.35; b.goal = fit(near ? bodies[p].at + F2(Float(rng.next(-0.6, 0.6)), Float(rng.next(-0.6, 0.6))) : F2(Float(rng.next(-3, 3)), Float(rng.next(-2.2, 2.6))))
    }
    func keyThrow(_ slot: Int) { if keyed.indices.contains(slot) { throwBall(keyed[slot], power: 0.75, at: match.turn) } }
    func keySmack(_ slot: Int) { if keyed.indices.contains(slot) { smack(keyed[slot]) } }
    private func throwBall(_ i: Int, power: Double, at: Int? = nil) {
        let b = bodies[i]; guard chaos, b.cool <= 0, b.out <= 0 else { return }; bodies[i].cool = 1.1; bodies[i].wind = 0; bodies[i].swing = 0.3; let speed = Float(5 + 9 * power); var from = F3(b.at.x, Person.floor + 1.55 - 0.5 * b.person.duck, b.at.y), v: F3
        if let j = at { let sloppy = players[i].bot.map { [0.60, 0.42, 0.28][$0] } ?? 0.14; let to = bodies[j].person.head - F3(0, 0.16, 0) + F3(Float(rng.next(-1, 1) * sloppy), Float(rng.next(-1, 1) * sloppy), Float(rng.next(-1, 1) * sloppy)), d = to - from, t = simd_length(d) / speed; v = d / t + F3(0, 4.9 * t, 0) } else { let f = F3(cos(b.face) * cos(b.pitch), sin(b.pitch), sin(b.face) * cos(b.pitch)); v = f * speed + F3(0, 0.9, 0); from += f * 0.3 }
        link?.send(.toss(id: players[i].id, from: V3(from), v: V3(v))); fly(i, from, v)
    }
    private func fly(_ i: Int, _ p: F3, _ v: F3) { bodies[i].swing = 0.3; tossed.append((p, v, i, 5, true, ballColors[Int(rng.next() * 7) + 1])); sound?.play(.whoosh, 0.6); if tossed.count > 24 { tossed.removeFirst() } }
    private func smack(_ i: Int) {
        let b = bodies[i]; guard chaos, b.cool <= 0, b.out <= 0 else { return }; bodies[i].cool = 0.9; bodies[i].swing = 0.35; sound?.play(.whoosh, 0.8); let f = F2(cos(b.face), sin(b.face))
        let hit = bodies.indices.filter { $0 != i && bodies[$0].out <= 0 && simd_distance(bodies[$0].at, b.at) < 1.25 && dot(simd_normalize(bodies[$0].at - b.at + F2(1e-4, 0)), f) > 0.5 }.min { simd_distance(bodies[$0].at, b.at) < simd_distance(bodies[$1].at, b.at) }
        link?.send(.smack(id: players[i].id, at: hit.map { players[$0].id } ?? -1)); if let j = hit, runs(players[j]) { hurt(j, by: i, 0.24, push: true) }
    }
    /// Decided on the Mac of whoever was hit, so nobody is hit by something they never saw.
    private func hurt(_ i: Int, by j: Int, _ h: Double, push: Bool) {
        let b = bodies[i]; guard b.out <= 0, b.safe <= 0 else { return }; let out = b.health - h <= 0.001; link?.send(.ouch(id: players[i].id, by: players[j].id, hurt: h, out: out)); if push { let d = b.at - bodies[j].at; bodies[i].at = fit(b.at + simd_normalize(d + F2(1e-4, 0)) * 0.35) }; struck(i, by: j, h, out)
        if phase == .aim, i == match.turn { rattle += h * 0.12; if mine { angle += (rng.next() < 0.5 ? -1 : 1) * rng.next(0.02, 0.05) * (push ? 2 : 1); tracker.cancel() } else if plan != nil { planAt = max(planAt, time - 3.4) }
            if out { let n = match.shots + 1; link?.send(.forfeit(id: players[i].id, n: n)); knocked() } }
    }
    private func struck(_ i: Int, by j: Int, _ h: Double, _ out: Bool) {
        bodies[i].health = max(0, bodies[i].health - h); bodies[i].dazed = 1.6; bodies[j].bonks += 1; sound?.play(.smack); let p = bodies[i].person.head; for _ in 0..<18 { sparks.append((p, F3(Float(rng.next(-1.5, 1.5)), Float(rng.next(0, 2)), Float(rng.next(-1.5, 1.5))), F3(1, 0.8, 0.2), Float(rng.next(0.25, 0.6)), Float(rng.next(0.008, 0.02)))) }
        if i == roamer || (i == match.turn && mine) { shock = 1; buzz?(.levelChange) }; if out { bodies[i].out = 4; sound?.play(.cheer); if i != match.turn { say("\(players[i].name.uppercased()) IS DOWN!", 1) } }
    }
    private func knocked() { guard phase == .aim else { return }; let who = match.turn, w = match.forfeit(); for s in w { say(s) }; if match.next == .play { ready() } else { after(w, who) } }
    private func missiles(_ t: Float) {
        for k in tossed.indices { var b = tossed[k]; b.life -= t; b.v.y -= 9.8 * t; let was = b.p; b.p += b.v * t
            if b.p.y < Person.floor + 0.035 { b.p.y = Person.floor + 0.035; b.v.y = abs(b.v.y) * 0.45; b.v.x *= 0.8; b.v.z *= 0.8; b.live = false }; if abs(b.p.x) > 4.7 { b.p.x = b.p.x > 0 ? 4.7 : -4.7; b.v.x *= -0.5; b.live = false; sound?.play(.thud, 0.5) }; if abs(b.p.z) > 3.7 { b.p.z = b.p.z > 0 ? 3.7 : -3.7; b.v.z *= -0.5; b.live = false; sound?.play(.thud, 0.5) }
            if abs(b.p.x) < 1.45, abs(b.p.z) < 0.82, b.p.y < 0.075, b.p.y > -0.3 { b.p.y = 0.075; b.v.y = abs(b.v.y) * 0.5; b.live = false; if b.v.y > 0.4 { sound?.play(.thud, 0.4) } }
            if b.live { for i in bodies.indices where i != b.by && bodies[i].out <= 0 { let h = bodies[i].person.head, foot = F3(bodies[i].at.x, Person.floor, bodies[i].at.y), mid = (was + b.p) / 2, e = h - foot, u = min(max(dot(mid - foot, e) / dot(e, e), 0), 1.05), d = simd_distance(mid, foot + e * u); if d < 0.23 + simd_distance(was, b.p) / 2 { b.live = false; b.v = -b.v * 0.25 + F3(0, 1.5, 0); if runs(players[i]) { hurt(i, by: b.by, 0.17, push: false) }; break } } }
            tossed[k] = b }
        tossed.removeAll { $0.life <= 0 }
    }
    /// Something is about to hit whoever is looking at this screen.
    private var danger: Bool { guard chaos else { return false }; let i = roamer ?? (mine ? match.turn : -1); guard i >= 0, bodies[i].safe <= 0 else { return false }; let h = bodies[i].person.head; return tossed.contains { b in guard b.live, b.by != i else { return false }; let d = h - b.p, t = dot(d, b.v) / max(dot(b.v, b.v), 0.1); return t > 0 && t < 0.8 && simd_length(b.p + b.v * t - h) < 0.8 } }

    // MARK: the picture
    private var drawn: [Ball] { sim?.balls ?? { var b = match.balls; if phase == .aim { b[0] = Ball(cue) }; return b }() }
    private func camera(_ dt: Float) {
        let d = way(angle), f = F3(Float(d.x), 0, Float(d.y)), c = F3(Float(cue.x), 0.03, Float(cue.y)); var e: F3, g: F3, v: Float = 48, k: Float = 5
        if let r = roamer { let b = bodies[r]; e = b.person.head + F3(0, 0.05, 0); if b.out > 0 { e.y = -0.5 }; g = e + F3(cos(b.face) * cos(b.pitch), sin(b.pitch), sin(b.face) * cos(b.pitch)); v = 66; k = 40
        } else if phase == .aim && mine {
            if overhead || (placing && !chaos) { e = F3(0, 2.55, 0.25); g = F3(0, 0, 0); v = 54; k = 7 } else { let a = Float(0.13 + 1.15 * tilt * tilt + 0.25 * tilt), r = Float(0.95 + 1.0 * tilt); e = c - f * cos(a) * r + F3(0, sin(a) * r + 0.03 - 0.12 * bodies[match.turn].person.duck, 0); g = c + f * Float(0.55 - 0.2 * tilt); v = 47; k = 14 }
        } else if phase == .aim { let s = F3(-f.z, 0, f.x); e = c - f * 1.05 + s * 1.15 + F3(0, 0.85, 0); g = c + f * 0.45 + F3(0, 0.05, 0); k = 2.5
        } else if phase == .roll { var mid = F3(), n: Float = 0; for b in sim?.balls ?? [] where b.state == .on { let w = Float(simd_length(b.v)) + 0.02; mid += F3(Float(b.p.x), 0, Float(b.p.y)) * w; n += w }; if n > 0 { mid /= n }
            if big, let l = pots.last, clock > l - 0.75, let p = outcome.pockets.last { let q = Table.pockets[p], o = F3(Float(q.c.x), 0, Float(q.c.y)), i = F3(Float(q.inward.x), 0, Float(q.inward.y)); e = o + i * 0.75 + F3(-i.z * 0.35, 0.42, i.x * 0.35); g = o + i * 0.08; v = 42; k = 4 } else { e = mid * 0.25 - f * 1.55 + F3(0, 1.45, 0); g = mid * 0.55; k = 1.9 }
        } else if phase == .intro { let u = Float(min(time / 3.4, 1)), a = 2.5 + 0.6 * u; e = F3(cos(a) * (2.6 - 0.5 * u), 1.15 - 0.45 * u, sin(a) * 1.9); g = F3(0.25, 0, 0); k = time < 0.05 ? 1000 : 6 } else { let a = Float(time) * 0.16; e = F3(cos(a) * 2.7, 1.15, sin(a) * 2.2); g = F3(0, 0, 0); k = 1.6 }
        let q = easing(k, dt); eye = mix3(eye, e, q); gaze = mix3(gaze, g, q); fov = mixf(fov, v, easing(5, dt))
    }
    func frame() -> Frame {
        var f = Frame(); f.time = Float(time); f.room = setup.room; let shake = Float(shock * shock) * 0.03; f.camera = Camera(eye: eye + F3(sin(Float(time) * 61), sin(Float(time) * 47 + 1), sin(Float(time) * 53 + 2)) * shake, look: gaze, fov: fov); f.focus = max(simd_distance(eye, F3(Float(cue.x), 0, Float(cue.y))), 1.1); if roamer != nil { f.focus = 3 }; f.shock = Float(shock)
        let R = Float(Table.R); for (i, b) in drawn.enumerated() where b.state != .down { let ahead = phase == .roll ? min(max((sim?.t ?? 0) - clock, 0), 0.004) : 0, p = b.p - (b.state == .on ? b.v * ahead : V2()); f.balls.append((i, F3(Float(p.x), R + Float(b.y), Float(p.y)), spin[i])) }
        f.posts = match.posts.enumerated().map { ($1, glow[$0 % 4]) }; let mineNow = mine && phase == .aim, r = roamer
        // The cue lies over the cushion, higher when the ball is close to it.
        if (phase == .aim && !(placing && mine)) || follow > 0 {
            let d = way(angle), b = -d; func edge(_ p: Double, _ v: Double, _ h: Double) -> Double { abs(v) < 1e-6 ? 9 : ((v > 0 ? h : -h) - p) / v }; let s = max(min(edge(cue.x, b.x, Table.halfL), edge(cue.y, b.y, Table.halfW)), 0.02), up = Float(clamp(atan2(0.052 - Table.R * (1 + tip.y * 0.9) + 0.006, s), 0.055, 0.5)), back = F3(Float(b.x) * cos(up), sin(up), Float(b.y) * cos(up)), side = F3(Float(-d.y), 0, Float(d.x)); let gap = phase == .aim ? 0.012 + 0.30 * Float(meter.draw) + 0.004 * sin(Float(time) * 2) : -0.05 + 0.3 * (0.45 - Float(follow)); let at = F3(Float(cue.x), R, Float(cue.y)) + side * (Float(tip.x) * R * 0.9) + F3(0, Float(tip.y) * R * 0.9, 0) + back * (R + gap); if phase == .aim || follow > 0.15 { f.things.append(Thing(.cue, along(at, back), linear(tints[turn.color]) * 0.8, .varnish)) }
        }
        for i in bodies.indices where chaos { if i == r || (i == match.turn && mine && (phase == .aim || phase == .roll) && bodies[i].out <= 0) { continue }; f.things += bodies[i].person.parts(Float(time)) }
        if let r { let b = bodies[r]; if b.out <= 0 { let w = simd_normalize(gaze - eye), s = simd_normalize(cross(w, F3(0, 1, 0))), u = cross(s, w), sw = Float(b.swing / 0.35), pull = Float(b.wind); if b.cool <= 0 { f.things.append(Thing(.ball, move(eye + w * (0.60 - 0.18 * pull) + s * 0.30 - u * (0.27 - 0.06 * pull)) * size(F3(repeating: 0.034)), ballColors[(r * 3 + 1) % 7 + 1], .ball, Float((r * 3 + 1) % 7 + 1), -1)) }; let a = simd_normalize(u * (1 - sw) + w * (0.35 + sw) - s * (0.15 + 1.0 * sw)); f.things.append(Thing(.cue, along(eye + w * 0.45 + s * (-0.30 + 0.45 * sw) - u * 0.42 + a * 1.15, -a), linear(tints[players[r].color]) * 0.8, .varnish)) } }
        for b in tossed { f.things.append(Thing(.sphere, move(b.p) * size(F3(repeating: 0.036)), b.c, .varnish)) }
        let w = simd_normalize(gaze - eye), sx = simd_normalize(cross(w, F3(0, 1, 0.001))), sy = cross(sx, w); for s in sparks { f.sparks.append(Thing(.disc, float4x4(F4(sx * s.s, 0), F4(w, 0), F4(sy * s.s, 0), F4(s.p, 1)), s.c * 4, .spark, glow: min(s.life * 4, 1), 0.2)) }
        if mineNow { lines(&f) }; return f
    }
    private func lines(_ f: inout Frame) {
        var m = Mesh(); m.mat = .line; func p(_ v: V2) -> F3 { F3(Float(v.x), 0.0022, Float(v.y)) }
        func ribbon(_ a: V2, _ b: V2, _ w: Double, _ c: F3, _ i: Float, _ j: Float) { let d = b - a, l = simd_length(d); guard l > 0.002 else { return }; let s = V2(-d.y, d.x) / l * w; m.color = c; for (q, u, v) in [(a - s, 0, i), (a + s, 1, i), (b + s, 1, j), (a - s, 0, i), (b + s, 1, j), (b - s, 0, j)] as [(V2, Float, Float)] { m.add(p(q), F3(0, 1, 0), F2(u, v)) } }
        func ring(_ c: V2, _ r: Double, _ k: F3, _ a: Float) { for i in 0..<32 { ribbon(c + way(Double(i) * .pi / 16) * r, c + way(Double(i + 1) * .pi / 16) * r, 0.0016, k, a, a) } }
        let white = F3(1, 1, 1); if placing { let ok = match.free(cue); ring(cue, Table.R * 1.5, ok ? F3(0.4, 1, 0.5) : F3(1, 0.3, 0.2), 0.9); if match.hand == .kitchen { return }; f.lines = m; return }
        guard line > 0 else { return }; let a = Aim.look(match.balls, posts: match.posts, from: cue, angle: angle), d = way(angle), wrong = a.ball.map { !match.targets.contains($0) && setup.mode != .cut && !match.opening } ?? false, k = wrong ? F3(1, 0.25, 0.2) : white
        ribbon(cue + d * Table.R * 1.2, a.end - d * Table.R, 0.0017, k, 0.75, 0.75); ring(a.end, Table.R - 0.0016, k, 0.7)
        if let h = a.ball, line > 1 { let b = match.balls[h].p; ribbon(b + a.object * Table.R, b + a.object * (0.08 + 0.42 * a.thick), 0.0017, k, 0.9, 0); ribbon(a.end + a.cue * Table.R, a.end + a.cue * (0.04 + 0.22 * (1 - a.thick * a.thick).squareRoot()), 0.0014, F3(0.6, 0.85, 1), 0.7, 0) }; f.lines = m
    }

    // MARK: the words
    private func write() {
        var b = board; let m = match, r = roamer; func par(_ n: Int) -> String { n == 0 ? "E" : n > 0 ? "+\(n)" : "\(n)" }
        // While balls roll this follows the picture, so a ball shows up the moment it drops.
        let now = sim?.balls ?? m.balls; b.rack = m.layout?.balls.count ?? (setup.mode == .nine ? 9 : 15); b.sunk.removeAll { $0 > b.rack || now[$0].state == .on }; b.sunk += (1...b.rack).filter { now[$0].state != .on && !b.sunk.contains($0) }
        b.seats = players.indices.map { i in var balls: [Int] = []; switch setup.mode { case .eight: let s = m.suit[m.side(i)]; if s > 0 { balls = Array(m.suitBalls(s)); if balls.allSatisfy({ now[$0].state != .on }) { balls.append(8) } }; case .cut: balls = Array(m.own(i)); default: break }; return .init(name: players[i].name, color: players[i].color, score: setup.mode == .golf ? par(m.toPar(i)) : "\(m.wins[m.side(i)])", balls: balls, on: i == m.turn && phase != .over, health: bodies[i].health, out: !m.alive(i), bot: players[i].bot != nil) }
        if let h = m.layout { b.title = "TABLE \(m.hole + 1)/\(setup.count)   PAR \(h.par)"; b.detail = "SHOT \(m.strokes + (phase == .aim ? 1 : 0))" } else { b.title = setup.mode.name.uppercased(); b.detail = setup.count > 1 ? "FIRST TO \(setup.count)" : "" }
        b.legal = setup.mode == .nine ? Array(m.targets.prefix(1)) : []; b.mine = mine && phase == .aim; b.roaming = r != nil; b.reticle = r != nil; b.duck = danger; b.clock = link != nil && b.mine && count < 16 ? Int(count) : nil; let who = r ?? (mine ? m.turn : 0); b.health = bodies[who].health
        if phase == .roll || phase == .over || phase == .show { b.prompt = "" } else if r != nil { b.prompt = bodies[r!].out > 0 ? "Knocked out" : "WASD move  ·  2 fingers look  ·  Pull + push throw  ·  Click smack  ·  Space duck" } else if mine { b.prompt = placing ? "Slide to move the ball  ·  Click to put it down" : (match.stats[match.turn].shots < 2 ? (match.opening ? "Pull back, push to shoot  ·  Two fingers aim  ·  B moves the ball" : "Pull back, push to shoot  ·  Two fingers aim") : "") } else { b.prompt = turn.bot != nil ? "" : "Waiting for \(turn.name)" }
        b.card = m.card; b.pars = setup.mode == .golf ? m.course.map { Hole.all[$0].par } : []; b.showCard = setup.mode == .golf && phase == .show; b.stats = m.stats; b.intro = phase == .intro; b.between = phase == .show && m.next == .rack && setup.mode != .golf; b.breaks = turn.name; b.length = Int(time); b.team = setup.mode == .eight && players.count == 4; if phase == .intro { b.prompt = "" }; if phase != .aim { meter.show = false }; if !mine || phase != .aim { meter.show = false }; board = b
    }
    // For tests and pictures.
    func pose(angle a: Double, tilt t: Double, draw: Double = 0) { angle = a; tilt = t; meter.draw = draw }
    func test(_ s: Shot) { cue = s.cue; placing = false; shoot(s) }
    func testThrow() { if let r = roamer, phase == .aim { throwBall(r, power: 0.8, at: match.turn) } }
    func fakeRoam(_ i: Int, _ at: F2, _ face: Float) { bodies[i].at = at; bodies[i].face = face; bodies[i].seen = at }
}
