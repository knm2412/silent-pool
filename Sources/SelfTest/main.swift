import Foundation
import simd
import PoolCore

var bad = 0
func check(_ ok: Bool, _ s: String) { print((ok ? "  ok   " : "  FAIL ") + s); if !ok { bad += 1 } }
func table(_ l: [Int: V2]) -> [Ball] { (0..<16).map { l[$0].map { Ball($0) } ?? Ball(V2(), .down) } }
func f(_ v: Double) -> String { String(format: "%.3f", v) }
let part = CommandLine.arguments.dropFirst().first ?? "all"

func physics() {
    print("physics"); let R = Table.R
    var s = Sim(table([0: V2(-1, 0)])); s.strike(Shot(angle: 0, speed: 0.8, cue: V2(-1, 0))); var o = s.finish(); check(o.at[0].x > 0.4 && o.at[0].x < 1.25 && abs(o.at[0].y) < 1e-6, "a soft shot rolls straight, \(f(o.at[0].x + 1)) m")
    // Stun, draw and follow on a straight shot.
    func after(_ top: Double) -> Double { var s = Sim(table([0: V2(-0.3, 0), 1: V2(0, 0)])); s.strike(Shot(angle: 0, speed: 2.2, top: top, cue: V2(-0.3, 0))); while s.t < 1.2 && !s.still { s.step() }; return s.balls[0].p.x + 2 * R }
    let a = after(-0.45), b = after(0), c = after(0.45); check(a < -0.15, "draw comes back \(f(a))"); check(abs(b) < 0.14, "centre stays \(f(b))"); check(c > 0.15, "follow goes on \(f(c))")
    // Ghost ball aim pots a cut shot at any speed.
    let ob = V2(0.7, 0.2), k = Table.pockets[5], d = simd_normalize(k.mouth - ob), g = ob - d * 2 * R, cue = V2(-0.2, 0.1), e = g - cue; for v in [1.2, 2.5, 5] { var s = Sim(table([0: cue, 1: ob])); s.strike(Shot(angle: atan2(e.y, e.x), speed: v, cue: cue)); let o = s.finish(); check(o.potted.contains(1), "cut shot drops at \(v) m/s") }
    // English off a cushion.
    func bank(_ side: Double) -> Double { var s = Sim(table([0: V2(0.3, 0)])); s.strike(Shot(angle: .pi / 2, speed: 2, side: side, cue: V2(0.3, 0))); while s.balls[0].v.y >= 0 { s.step() }; return s.balls[0].v.x }
    check(bank(0).magnitude < 1e-6, "a square bank comes back square"); check(bank(0.4) * bank(-0.4) < 0 && abs(bank(0.4)) > 0.1, "side spin turns a bank, \(f(bank(0.4)))"); check(bank(0.4) < 0, "right spin goes right, seen from the shooter")
    // Breaks: nothing escapes, overlaps or gains energy.
    var pots = 0, worst = 1.0, long = 0.0, spread = 0.0; let t0 = Date(); for i in 1...60 { var q = Setup(); q.mode = .eight; q.count = 1; q.seed = i; let m = Match(q, [Player(id: 0, name: "a", color: 0), Player(id: 1, name: "b", color: 1)]); let sh = Bot.shot(m, level: 1, seed: i); var s = Sim(m.balls); s.strike(sh); let e0 = sh.speed * sh.speed * 1.01; while !s.still && s.t < 40 { s.step(); if s.balls.reduce(0, { $0 + ($1.state == .on ? simd_length_squared($1.v) : 0) }) > e0 { check(false, "energy") ; break } }
        long = max(long, s.t); let o = s.seal(); pots += o.potted.count; for a in 0..<16 where o.on[a] { if abs(o.at[a].x) > 1.32 || abs(o.at[a].y) > 0.69 { check(false, "ball \(a) got out") }; if o.at[a].x < 0 { spread += 1 }; for b in 0..<a where o.on[b] { worst = min(worst, simd_distance(o.at[a], o.at[b]) / (2 * R)) } } }
    check(worst > 0.999, "balls never overlap (\(f(worst)))"); check(long < 25, "breaks end, longest \(f(long)) s"); print("  60 breaks: \(f(Double(pots) / 60)) balls down each, \(f(spread / 60)) past the middle, \(f(Date().timeIntervalSince(t0) / 60 * 1000)) ms each")
    var a1 = Sim(table([0: V2(-1, 0), 1: V2(0.3, 0.1), 2: V2(0.6, -0.1)])), a2 = a1; a1.strike(Shot(angle: 0.3, speed: 6, cue: V2(-1, 0))); a2 = a1; check(a1.finish() == a2.finish(), "the same shot twice gives the same result")
    s = Sim(table([0: V2(-1.0, -0.60)])); s.strike(Shot(angle: 0, speed: 1.6, cue: V2(-1.0, -0.60))); o = s.finish(); check(o.scratch && o.pockets == [2], "a ball along the rail passes the side pocket and drops in the corner")
    var p = Sim(table([0: V2(-0.5, 0)]), posts: [V2(0, 0)]); p.strike(Shot(angle: 0, speed: 2, cue: V2(-0.5, 0))); o = p.finish(); check(o.at[0].x < -0.05, "a post stops the ball")
}
func people(_ n: Int) -> [Player] { (0..<n).map { Player(id: $0, name: "P\($0)", color: $0) } }
func made(_ m: Mode, _ n: Int, _ c: Int) -> Match { var s = Setup(); s.mode = m; s.count = c; s.seed = 4; return Match(s, people(n)) }
func out(_ m: Match, first: Int?, _ potted: [Int] = [], rail: Bool = true) -> Outcome { var o = Outcome(); o.first = first; o.potted = potted; o.pockets = potted.map { _ in 0 }; o.rail = rail; o.at = m.balls.map(\.p); o.on = m.balls.enumerated().map { $1.state == .on && !potted.contains($0) }; return o }
func rules() {
    print("rules"); var m = made(.eight, 2, 1); check(m.hand == .kitchen && !m.free(V2(0, 0)) && m.free(V2(-0.8, 0.2)), "break from the kitchen")
    _ = m.apply(out(m, first: 1, [])); check(m.turn == 1 && m.hand == .no, "a dry break passes the turn"); _ = m.apply(out(m, first: 9, [9])); check(m.turn == 1 && m.suit == [1, 2], "potting decides stripes"); _ = m.apply(out(m, first: 3)); check(m.turn == 0 && m.hand == .anywhere, "wrong ball first is a foul")
    _ = m.apply(out(m, first: 2, [0])); check(m.turn == 1 && m.hand == .anywhere && m.balls[0].state == .on, "a scratch gives ball in hand"); _ = m.apply(out(m, first: 10, rail: false)); check(m.turn == 0 && m.hand == .anywhere, "no rail is a foul")
    var e = m; _ = e.apply(out(e, first: 1, [1, 8])); check(e.next == .over && e.winner == 1, "the 8 too early loses"); _ = m.apply(out(m, first: 1, [1, 2, 3, 4, 5, 6, 7])); check(m.turn == 0 && m.targets == [8], "then only the 8 is left"); _ = m.apply(out(m, first: 8, [8])); check(m.winner == 0, "sinking it wins")
    var d = made(.eight, 4, 2); _ = d.apply(out(d, first: 1)); _ = d.apply(out(d, first: 1)); check(d.turn == 2 && d.side(2) == 0, "in doubles partners take turns")
    var n = made(.nine, 3, 2); check(n.targets == [1], "9-ball starts at the 1"); _ = n.apply(out(n, first: 1, [2])); check(n.turn == 0, "a pot plays on"); _ = n.apply(out(n, first: 3)); check(n.turn == 1 && n.hand == .anywhere, "not the lowest is a foul"); _ = n.apply(out(n, first: 1, [9])); check(n.next == .rack && n.wins == [0, 1, 0], "a combination on the 9 wins the rack"); n.advance(); check(n.turn == 1 && n.targets == [1] && n.next == .play, "the winner breaks"); _ = n.apply(out(n, first: 1, [9, 0])); check(n.balls[9].state == .on && n.next == .play, "the 9 comes back after a scratch")
    var c = made(.cut, 3, 1); _ = c.apply(out(c, first: 6, [6])); check(c.turn == 0, "cutthroat: sinking theirs plays on"); _ = c.apply(out(c, first: 6, [7, 8, 9, 10])); check(!c.alive(1) && c.turn == 0, "out with no balls"); _ = c.apply(out(c, first: 11)); check(c.turn == 2, "and is skipped"); _ = c.apply(out(c, first: 1, [1, 2, 3, 4, 5])); check(c.winner == 2, "last one alive wins")
    var z = made(.eight, 2, 1); _ = z.apply(out(z, first: 1, [1])); _ = z.apply(out(z, first: 2, [2, 3])); _ = z.apply(out(z, first: 9)); _ = z.apply(out(z, first: 9, [0])); let q = z.stats; check(q[0].potted == 3 && q[0].best == 3 && q[0].shots == 3 && q[0].made == 2 && q[0].fouls == 1 && q[1].fouls == 1 && q[1].potted == 0, "match stats add up \(q)")
    var l = Setup(); l.mode = .eight; let first = Set((1...40).map { l.seed = $0 * 97; return Match(l, people(2)).turn }); check(first == [0, 1], "either player may break first")
    var g = made(.golf, 2, 3); let par = g.layout!.par; let all = (1..<16).filter { g.balls[$0].state == .on }; _ = g.apply(out(g, first: 1, all)); check(g.card[0][0] == 1 && g.next == .table, "golf: one shot, next player"); g.advance(); check(g.turn == 1, "same table again"); _ = g.apply(out(g, first: 1, [0])); check(g.strokes == 2 && g.hand == .anywhere, "a scratch costs a shot"); for _ in 0..<9 where g.next == .play { _ = g.apply(out(g, first: 1)) }; check(g.card[1][0] == par + Hole.mercy && g.next == .rack, "picked up after par +\(Hole.mercy)"); g.advance(); check(g.hole == 1 && g.turn == 0, "next table")
    for h in Hole.all { for (i, a) in (h.balls + [h.cue]).enumerated() { if !Table.inside(a) { check(false, "\(h.name) ball \(i) is off the table") }; for b in (h.balls + [h.cue]).dropFirst(i + 1) where simd_distance(a, b) < 2 * Table.R { check(false, "\(h.name) overlaps") }; for q in h.posts where simd_distance(a, q) < Table.R + Sim.postR { check(false, "\(h.name) post") } } }
}
func stroke() {
    print("stroke"); func swing(_ mm: Double, _ quick: Double, _ lean: Double = 0) -> (power: Double, bent: Double)? { let s = Stroke(); var t = 0.0, y = 60.0, x = 50.0; func at() { s.update([Finger(id: 1, pos: V2(x, y))], pressed: false, at: t); t += 0.008 }; at(); while y > 60 - mm { y -= 0.8; at() }; for _ in 0..<12 where s.hit == nil { at() }; for _ in 0..<400 where s.hit == nil && y < 75 { y += quick * 0.008; x += quick * 0.008 * lean; at() }; return s.hit }
    let a = swing(42, 400), b = swing(12, 250), c = swing(30, 25), d = swing(30, 400, 0.3); check(a.map { $0.power > 0.95 } ?? false, "a full pull is full power"); check(b.map { $0.power > 0.2 && $0.power < 0.35 && $0.bent == 0 } ?? false, "a short pull is a soft shot"); check(c == nil, "creeping forward is not a shot"); check(d.map { $0.bent > 5 } ?? false, "a crooked push is noticed")
    let s = Stroke(); s.update([Finger(id: 1, pos: V2(20, 20)), Finger(id: 2, pos: V2(40, 20))], pressed: false, at: 0); for i in 1...20 { s.update([Finger(id: 1, pos: V2(20 + Double(i), 20)), Finger(id: 2, pos: V2(40 + Double(i), 20))], pressed: false, at: Double(i) * 0.01) }; check(s.turn > 0.02 && s.hit == nil, "two fingers aim"); s.update([Finger(id: 1, pos: V2(20, 20))], pressed: false, at: 1); s.update([Finger(id: 1, pos: V2(20, 0))], pressed: false, at: 1.1); check(s.phase == .ready, "one finger left over does nothing")
    s.update([], pressed: false, at: 2); s.update([Finger(id: 5, pos: V2(20, 20))], pressed: true, at: 2.1); s.update([Finger(id: 5, pos: V2(25, 23))], pressed: true, at: 2.2); check(s.tip == V2(5, 3) && s.phase == .ready, "press and slide moves the tip")
}
func play(_ m0: Match, _ level: Int, _ seed: Int) -> (Match, Int) { var m = m0, n = 0; while m.next != .over && n < 400 { if m.next != .play { m.advance(); continue }; n += 1; let s = Bot.shot(m, level: m.players[m.turn].bot ?? level, seed: seed * 1000 + n); if !m.allows(s) { check(false, "a bot shot that is not allowed"); break }; var q = Sim(m.balls, posts: m.posts); q.strike(s); _ = m.apply(q.finish()) }; return (m, n) }
let lock = NSLock()
/// Pool Golf played by one level of bot, to see what par should be.
func golf(_ level: Int, rounds N: Int) {
    var sum = [Double](repeating: 0, count: 18), one = [Int](repeating: 0, count: 18)
    DispatchQueue.concurrentPerform(iterations: N) { k in var s = Setup(); s.mode = .golf; s.count = 18; s.seed = k; let (m, _) = play(Match(s, people(1)), level, k + 1); lock.lock(); check(m.next == .over, "golf, \(Bot.names[level]) round \(k): \(m.toPar(0)) to par"); for h in 0..<18 { sum[h] += Double(m.card[0][h]); if m.card[0][h] == 1 { one[h] += 1 } }; lock.unlock() }
    for (i, h) in Hole.all.enumerated() { print("  \(h.name.padding(toLength: 16, withPad: " ", startingAt: 0)) par \(h.par)  \(Bot.names[level]) \(f(sum[i] / Double(N)))  aces \(one[i])") }
}
func games(_ m: Mode) {
    let n = m.seats[0]; var won = [Int](repeating: 0, count: n), shots = 0, bad = 0
    DispatchQueue.concurrentPerform(iterations: 16) { k in var s = Setup(); s.mode = m; s.count = 1; s.seed = k; let p = (0..<n).map { Player(id: $0, name: "b", color: $0, bot: (($0 + k) % n) * (n == 2 ? 4 : 2)) }; let (r, c) = play(Match(s, p), 0, k + 3); lock.lock(); if let w = r.winner { won[(w + k) % n] += 1 } else { bad += 1 }; shots += c; lock.unlock() }
    check(bad == 0, "\(m.name): all games end, wins by level \(won), \(shots / 16) shots each")
}
/// Every level of bot has to beat the one below it more often than not.
func ladder(_ l: Int) {
    let N = 40; do { var won = 0; DispatchQueue.concurrentPerform(iterations: N) { k in var s = Setup(); s.mode = .eight; s.count = 1; s.seed = k * 7 + l; let up = k % 2; let (r, _) = play(Match(s, [Player(id: 0, name: "a", color: 0, bot: up == 0 ? l : l - 1), Player(id: 1, name: "b", color: 1, bot: up == 1 ? l : l - 1)]), 0, k + l * 100); lock.lock(); if r.winner == up { won += 1 }; lock.unlock() }; check(won * 100 >= N * 55, "\(Bot.names[l]) beats \(Bot.names[l - 1]) in \(won) of \(N)") }
}
func think() { var s = Setup(); s.mode = .eight; s.count = 1; var m = Match(s, people(2)); _ = m.apply({ var q = Sim(m.balls); q.strike(Bot.shot(m, level: 1, seed: 1)); return q.finish() }()); for l in Bot.names.indices { let t = Date(); _ = Bot.shot(m, level: l, seed: 9); print("  thinking, level \(l): \(f(Date().timeIntervalSince(t))) s") } }
func link(far: Bool) {
    print(far ? "link over the internet" : "link nearby"); func wait(_ sec: Double, _ ok: () -> Bool) -> Bool { let t = Date(); while !ok() && Date().timeIntervalSince(t) < sec { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }; return ok() }
    let h = Link(), a = Link(), b = Link(); var got: [String: [Message]] = [:]; for (n, l) in [("h", h), ("a", a), ("b", b)] { l.heard = { got[n, default: []].append($0) }; l.lost = { print("  \(n) lost: \($0)") } }
    var s = Setup(); s.mode = .nine; s.count = 1; try! h.host(name: "Hana", color: 0, setup: s, announce: false)
    if far { h.openCode(); guard wait(25, { h.code != nil }) else { check(false, "no message service answered"); return }; print("  code \(h.code!)"); a.join(code: h.code!, name: "Abe", color: 0); b.join(code: h.code!, name: "Abe", color: 3) } else { guard wait(5, { h.port != 0 }) else { check(false, "no port"); return }; a.join(Link.local(h.port), name: "Abe", color: 0); b.join(Link.local(h.port), name: "Abe", color: 3) }
    check(wait(12) { h.players.count == 3 && a.players.count == 3 && b.players.count == 3 }, "three in the lobby"); h.addBot(2); check(wait(5) { a.players.count == 4 && a.players.last?.bot == 2 }, "with a bot"); h.start(); func started(_ n: String) -> (Setup, [Player])? { for m in got[n] ?? [] { if case .start(let p, let s) = m { return (s, p) } }; return nil }
    guard wait(8, { started("h") != nil && started("a") != nil && started("b") != nil }) else { check(false, "start"); return }; check(started("a")! == started("h")!, "everyone starts the same game"); let (st, pl) = started("h")!, m = Match(st, pl), sh = Bot.shot(m, level: 0, seed: 1); var q = Sim(m.balls); q.strike(sh); let o = q.finish(); let ia = a.me; a.send(.shot(id: ia, n: 1, sh, o))
    func shot(_ n: String) -> Outcome? { for m in got[n] ?? [] { if case .shot(_, _, _, let o) = m { return o } }; return nil }; check(wait(8) { shot("h") == o && shot("b") == o }, "a shot reaches everyone, exactly"); check(shot("a") == nil, "but not the one who played it"); a.send(.shot(id: 0, n: 2, sh, o)); a.stop(); check(wait(20) { (got["b"] ?? []).contains { if case .left(let i) = $0 { return i == ia }; return false } }, "leaving is told"); check((got["b"] ?? []).filter { if case .shot = $0 { return true }; return false }.count == 1, "nobody can shoot for another"); h.stop(); b.stop(); _ = wait(1) { false }
}
switch part { case "physics": physics(); case "rules": rules(); case "stroke": stroke(); case "link": link(far: false); case "far": link(far: true); case "golf1": golf(2, rounds: 3); case "golf2": golf(4, rounds: 3); case "ladder1", "ladder2", "ladder3", "ladder4": ladder(Int(part.suffix(1))!); case "eight": games(.eight); case "nine": games(.nine); case "cut": games(.cut); case "think": think(); default: print("parts: physics rules stroke link far golf1 golf2 eight nine cut think ladder1-4"); exit(2) }
print(bad == 0 ? "All good" : "\(bad) FAILED"); exit(bad == 0 ? 0 : 1)
