import SwiftUI
import PoolCore

func arcade(_ s: CGFloat) -> Font { .custom("AvenirNextCondensed-Heavy", size: s) }
func plain(_ s: CGFloat) -> Font { .custom("AvenirNext-Medium", size: s) }
func hue(_ i: Int) -> Color { let c = tints[i % 8]; return Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z)) }
func ink(_ c: F3) -> Color { Color(red: Double(pow(c.x, 1 / 2.2)), green: Double(pow(c.y, 1 / 2.2)), blue: Double(pow(c.z, 1 / 2.2))) }
let gold = Color(red: 0.95, green: 0.78, blue: 0.42), night = Color(red: 0.045, green: 0.045, blue: 0.055), dim = Color.white.opacity(0.62)

struct Soft: SwiftUI.Shape { var by: CGFloat = 10; func path(in r: CGRect) -> Path { Path(roundedRect: r, cornerRadius: min(by, r.height / 2), style: .continuous) } }
struct BallIcon: View { var n: Int, s: CGFloat = 20
    var body: some View { let c = ink(ballColors[n]); ZStack { Circle().fill(n > 8 ? Color(white: 0.96) : c); if n > 8 { Rectangle().fill(c).frame(height: s * 0.56) }; Circle().fill(Color(white: 0.96)).frame(width: s * 0.52); Text("\(n)").font(.custom("AvenirNext-Heavy", size: s * 0.38)).foregroundStyle(.black); Circle().fill(RadialGradient(colors: [.white.opacity(0.55), .clear], center: UnitPoint(x: 0.35, y: 0.25), startRadius: 0, endRadius: s * 0.4)) }.frame(width: s, height: s).clipShape(Circle()) }
}

/// One ball somebody has to sink: the ball while it is up, a dark hole with its number once it is down.
struct Slot_: View { var n: Int, down: Bool, s: CGFloat
    var body: some View { ZStack { Circle().fill(.black.opacity(0.55)).overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 1)); Text("\(n)").font(.custom("AvenirNext-Heavy", size: s * 0.42)).foregroundStyle(.white.opacity(0.30)); if !down { BallIcon(n: n, s: s).transition(.scale.combined(with: .opacity)) } }.frame(width: s, height: s).animation(.easeIn(duration: 0.25), value: down) }
}
/// The rail that sunk balls roll down, first one at the bottom.
struct Rail: View { var b: Board; let s: CGFloat = 23
    var body: some View { VStack(spacing: 1) { ForEach(b.sunk.reversed(), id: \.self) { BallIcon(n: $0, s: s).transition(.asymmetric(insertion: .offset(y: -160).combined(with: .opacity), removal: .opacity)) } }.frame(width: s, height: CGFloat(b.rack) * (s + 1), alignment: .bottom).padding(5).background(Capsule().fill(night.opacity(0.72)).overlay(Capsule().strokeBorder(.white.opacity(0.20), lineWidth: 1.5))).animation(.easeIn(duration: 0.35), value: b.sunk) }
}

// MARK: while playing
final class Screen: ObservableObject { @Published var b = Board(); @Published var paused = false }
final class Gauge: ObservableObject { @Published var m = Meter() }

struct HUDView: View {
    @ObservedObject var s: Screen; let g: Gauge
    var body: some View {
        let b = s.b
        ZStack {
            if b.intro { Intro(b: b) } else {
                VStack(spacing: 10) { Score(b: b); if let n = b.legal.first { HStack(spacing: 7) { Text("Hit first").font(plain(14)).foregroundStyle(dim); BallIcon(n: n, s: 24) }.padding(.horizontal, 14).frame(height: 34).background(Soft().fill(night.opacity(0.7))) }; Spacer(); if !b.prompt.isEmpty { Text(b.prompt).font(plain(15)).foregroundStyle(.white.opacity(0.88)).padding(.horizontal, 18).frame(height: 34).background(Soft().fill(night.opacity(0.6))) } }.padding(.vertical, 24)
                if b.between { Between(b: b) } else { Shout(text: b.shout).id(b.shoutID) }
                if let c = b.clock { Text("\(c)").font(arcade(60)).foregroundStyle(c < 6 ? .red : .white).monospacedDigit().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(.top, 24).padding(.trailing, 40) }
                Rail(b: b).padding(.trailing, 24).padding(.bottom, 40).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                Meters(g: g); if b.showCard { VStack { Spacer(); Card(b: b).padding(.bottom, 80) } }
            }
        }.allowsHitTesting(false)
    }
}
/// The score, the way it looks on television.
struct Score: View { var b: Board
    var two: Bool { b.seats.count == 2 && b.pars.isEmpty || b.team }
    func on(_ k: Int) -> Bool { b.seats.indices.contains { $0 % 2 == k && b.seats[$0].on } }
    func name(_ k: Int) -> some View { HStack(spacing: 8) { ForEach(Array(stride(from: k, to: b.seats.count, by: 2)), id: \.self) { i in HStack(spacing: 6) { Circle().fill(hue(b.seats[i].color)).frame(width: 9); Text(b.seats[i].name).font(plain(18)).foregroundStyle(b.seats[i].on ? .white : dim).lineLimit(1).fixedSize() } } } }
    func row(_ k: Int) -> some View { let l = b.seats[k].balls; return HStack(spacing: 4) { ForEach(l, id: \.self) { Slot_(n: $0, down: b.sunk.contains($0), s: 23) } }.frame(height: 24) }
    func half(_ k: Int) -> some View { VStack(alignment: k == 0 ? .trailing : .leading, spacing: 4) { name(k); if b.seats.contains(where: { !$0.balls.isEmpty }) { row(k) } }.frame(width: 270, alignment: k == 0 ? .trailing : .leading).padding(.vertical, 9).padding(.horizontal, 16).overlay(alignment: .bottom) { Rectangle().fill(on(k) ? gold : .clear).frame(height: 3) } }
    var body: some View { Group { if two { HStack(spacing: 0) { half(0); HStack(spacing: 10) { Text(b.seats[0].score); Text("–").foregroundStyle(dim); Text(b.seats[1].score) }.font(arcade(30)).monospacedDigit().foregroundStyle(.white).frame(width: 96); half(1) }
        } else { HStack(spacing: 0) { ForEach(b.seats.indices, id: \.self) { i in let p = b.seats[i]; VStack(spacing: 4) { HStack(spacing: 8) { Circle().fill(hue(p.color)).frame(width: 9); Text(p.name).font(plain(17)).foregroundStyle(p.on ? .white : dim).lineLimit(1); Text(p.score).font(arcade(23)).foregroundStyle(.white) }; if !p.balls.isEmpty { HStack(spacing: 3) { ForEach(p.balls, id: \.self) { Slot_(n: $0, down: b.sunk.contains($0), s: 21) } } } }.padding(.horizontal, 20).frame(minWidth: 150).padding(.vertical, 9).overlay(alignment: .bottom) { Rectangle().fill(p.on ? gold : .clear).frame(height: 3) }.opacity(p.out ? 0.4 : 1) }; if !b.pars.isEmpty { VStack(spacing: 1) { Text(b.title).font(plain(14)).foregroundStyle(dim); Text(b.detail).font(arcade(17)).foregroundStyle(gold) }.padding(.horizontal, 20) } } } }.background(Soft().fill(night.opacity(0.80))).clipShape(Soft()).fixedSize() }
}
struct Intro: View { var b: Board; @State private var on = false
    func who(_ i: Int) -> some View { HStack(spacing: 14) { Circle().fill(hue(b.seats[i].color)).frame(width: 16); Text(b.seats[i].name).font(arcade(b.seats.count > 2 ? 46 : 64)).foregroundStyle(.white).lineLimit(1) } }
    var body: some View { VStack { Spacer(); VStack(spacing: 12) { Text([b.title, b.detail].filter { !$0.isEmpty }.joined(separator: "  ·  ")).font(plain(19)).foregroundStyle(gold); HStack(spacing: 30) { ForEach(b.seats.indices, id: \.self) { i in if i > 0 { Text("vs").font(plain(22)).foregroundStyle(dim) }; who(i) } }; if b.pars.isEmpty { Text("\(b.breaks) breaks").font(plain(19)).foregroundStyle(.white.opacity(0.85)) } }.padding(.vertical, 30).frame(maxWidth: .infinity).background(LinearGradient(colors: [.clear, night.opacity(0.88), night.opacity(0.88), .clear], startPoint: .leading, endPoint: .trailing)).opacity(on ? 1 : 0).offset(y: on ? 0 : 16); Spacer().frame(height: 110) }.onAppear { withAnimation(.easeOut(duration: 0.5)) { on = true } } }
}
/// Between racks.
struct Between: View { var b: Board
    var body: some View { VStack(spacing: 14) { Text(b.shout.isEmpty ? "Next rack" : b.shout).font(arcade(34)).foregroundStyle(gold); HStack(spacing: 34) { ForEach(0..<(b.team ? 2 : b.seats.count), id: \.self) { i in VStack(spacing: 0) { Text(b.seats[i].score).font(arcade(84)).foregroundStyle(.white); Text(b.team ? "\(b.seats[i].name) & \(b.seats[i + 2].name)" : b.seats[i].name).font(plain(18)).foregroundStyle(dim) }.frame(minWidth: 130) } }; Text(b.detail).font(plain(16)).foregroundStyle(dim) }.padding(.horizontal, 50).padding(.vertical, 28).background(Soft(by: 18).fill(night.opacity(0.86))) }
}
struct Shout: View { var text: String; @State private var on = false
    var body: some View { Text(text).font(arcade(58)).foregroundStyle(.white).shadow(color: .black.opacity(0.85), radius: 12, y: 2).scaleEffect(on ? 1 : 1.12).opacity(on && !text.isEmpty ? 1 : 0).offset(y: -190).onAppear { withAnimation(.easeOut(duration: 0.18)) { on = true } } }
}
/// How hard, and where the tip meets the ball.
struct Meters: View { @ObservedObject var g: Gauge
    var body: some View { let m = g.m; if m.show { HStack(alignment: .bottom) {
        ZStack { Circle().fill(RadialGradient(colors: [Color(white: 0.98), Color(white: 0.70)], center: UnitPoint(x: 0.4, y: 0.3), startRadius: 4, endRadius: 70)); Path { p in p.move(to: CGPoint(x: 44, y: 8)); p.addLine(to: CGPoint(x: 44, y: 80)); p.move(to: CGPoint(x: 8, y: 44)); p.addLine(to: CGPoint(x: 80, y: 44)) }.stroke(.black.opacity(0.13)); Circle().fill(Color(red: 0.75, green: 0.10, blue: 0.10)).frame(width: 15).offset(x: m.tip.x * 70, y: -m.tip.y * 70) }.frame(width: 88, height: 88).shadow(color: .black.opacity(0.5), radius: 8).overlay(alignment: .top) { Text("Click + slide").font(plain(12)).foregroundStyle(.white.opacity(0.75)).fixedSize().offset(y: -22) }
        Spacer()
        VStack(spacing: 8) { Text("\(Int(m.power * 100))").font(arcade(26)).foregroundStyle(.white).monospacedDigit(); ZStack(alignment: .bottom) { Capsule().fill(night.opacity(0.75)); Capsule().fill(LinearGradient(colors: [Color(red: 0.90, green: 0.25, blue: 0.18), gold, .white], startPoint: .top, endPoint: .bottom)).mask(alignment: .bottom) { Rectangle().frame(height: 280 * m.power) }; Capsule().fill(.white).frame(width: 26, height: 3).offset(y: -277 * min(m.draw, 1)) }.frame(width: 14, height: 280) }
    }.padding(.leading, 44).padding(.trailing, 80).padding(.bottom, 40).frame(maxHeight: .infinity, alignment: .bottom) } }
}
struct Card: View { var b: Board
    var body: some View { let n = b.pars.count, w: CGFloat = n > 9 ? 40 : 52; VStack(spacing: 3) {
        line("Table", (1...max(n, 1)).map { "\($0)" }, "Total", w, .white.opacity(0.7)); line("Par", b.pars.map { "\($0)" }, "\(b.pars.reduce(0, +))", w, gold)
        ForEach(b.seats.indices, id: \.self) { i in Row_(p: b.seats[i], l: b.card[i], pars: b.pars, w: w) }
    }.padding(22).background(Soft(by: 16).fill(night.opacity(0.90))) }
    func line(_ a: String, _ l: [String], _ t: String, _ w: CGFloat, _ c: Color) -> some View { HStack(spacing: 3) { Text(a).font(plain(14)).frame(width: 140, alignment: .leading); ForEach(l.indices, id: \.self) { Text(l[$0]).font(plain(15)).frame(width: w) }; Text(t).font(plain(14)).frame(width: 80) }.foregroundStyle(c) }
}

struct Row_: View { var p: Board.Seat, l: [Int], pars: [Int], w: CGFloat
    var body: some View { HStack(spacing: 3) { Text(p.name).font(plain(17)).foregroundStyle(hue(p.color)).frame(width: 140, alignment: .leading); ForEach(pars.indices, id: \.self) { h in Cell(s: l[h], d: l[h] - pars[h], w: w) }; Text(p.score).font(arcade(22)).foregroundStyle(Color.white).frame(width: 80) } }
}
struct Cell: View { var s: Int, d: Int, w: CGFloat
    var back: Color { if s == 0 { return Color.white.opacity(0.05) }; if d < 0 { return gold }; return d == 0 ? Color.white.opacity(0.16) : Color.red.opacity(0.35) }
    var body: some View { Text(s == 0 ? "·" : "\(s)").font(arcade(18)).foregroundStyle(d < 0 && s > 0 ? Color.black : Color.white).frame(width: w, height: 30).background(back) }
}

/// Everybody's match in numbers.
struct Numbers: View { var b: Board
    func line(_ n: String, _ c: Color, _ l: [String], _ f: Font, _ k: Color) -> some View { HStack(spacing: 0) { HStack(spacing: 8) { Circle().fill(c).frame(width: 9); Text(n).font(plain(17)).lineLimit(1) }.frame(width: 190, alignment: .leading); ForEach(l.indices, id: \.self) { Text(l[$0]).font(f).monospacedDigit().frame(width: 96) } }.foregroundStyle(k) }
    var body: some View { VStack(spacing: 9) { line("", .clear, (b.pars.isEmpty ? ["Racks"] : ["Score"]) + ["Potted", "Best run", "Success", "Fouls"], plain(13), dim); ForEach(b.seats.indices, id: \.self) { i in let s = b.stats.indices.contains(i) ? b.stats[i] : Stat(); line(b.seats[i].name, hue(b.seats[i].color), [b.seats[i].score, "\(s.potted)", "\(s.best)", s.shots > 0 ? "\(s.made * 100 / s.shots)%" : "–", "\(s.fouls)"], arcade(22), .white) } }.padding(.horizontal, 28).padding(.vertical, 18).background(Soft(by: 16).fill(night.opacity(0.85))) }
}
struct Dot: View { var c: Int, s: CGFloat, go: () -> Void; var body: some View { Button(action: go) { Circle().fill(hue(c)).frame(width: s) }.buttonStyle(.plain) } }
/// One player before a game on this Mac.
struct SlotView: View { @ObservedObject var m: Menu; let i: Int
    var s: Slot { m.prefs.slots.indices.contains(i) ? m.prefs.slots[i] : Slot(name: "", color: 0) }
    var name: Binding<String> { Binding(get: { s.name }, set: { if m.prefs.slots.indices.contains(i) { m.prefs.slots[i].name = String($0.prefix(12)) } }) }
    func recolor() { m.click(); m.prefs.slots[i].color = (1...8).map { (s.color + $0) % 8 }.first { c in !m.prefs.slots.contains { $0.color == c } } ?? s.color }
    var body: some View { HStack(spacing: 10) { Dot(c: s.color, s: 20, go: recolor); if s.bot == nil { TextField("Name", text: name).textFieldStyle(.plain).font(plain(17)).foregroundStyle(Color.white) } else { Text(s.name).font(plain(17)).foregroundStyle(Color.white).frame(maxWidth: .infinity, alignment: .leading) }; if m.prefs.slots.count > 2 { Button { m.click(); m.prefs.slots.remove(at: i); m.fill() } label: { Image(systemName: "xmark").foregroundStyle(dim) }.buttonStyle(.plain) } }.padding(.horizontal, 14).frame(width: 178, height: 46).background(Soft().fill(Color.white.opacity(0.09))) }
}

// MARK: menus
struct Slot: Codable, Equatable { var name: String, color: Int, bot: Int? = nil }
struct Prefs: Codable { var slots = [Slot(name: "Player 1", color: 0), Slot(name: "Player 2", color: 1)], setup = Setup(), online = "Player", tint = 0, level = 1, sound = true, taps = true, line = 2, best: [Int: Int] = [:]
    static func load(_ d: UserDefaults) -> Prefs { var p = d.data(forKey: "prefs2").flatMap { try? JSONDecoder().decode(Prefs.self, from: $0) } ?? Prefs(); p.setup.chaos = false; return p }
    func save(_ d: UserDefaults) { if let j = try? JSONEncoder().encode(self) { d.set(j, forKey: "prefs2") } } }
final class Menu: ObservableObject {
    enum Page { case home, solo, local, online, how, settings }; enum Look { case menu, pause, end }
    @Published var page = Page.home
    @Published var look = Look.menu
    @Published var prefs = Prefs()
    @Published var note = ""
    @Published var code = ""
    @Published var final_: Board?
    @Published var winner = ""
    @Published var online = false
    @Published var tick = 0
    let link: PoolCore.Link; var go: () -> Void = {}, resume: () -> Void = {}, quit: () -> Void = {}, again: () -> Void = {}, ask: () -> Void = {}, changed: () -> Void = {}, click: () -> Void = {}
    init(_ l: PoolCore.Link) { link = l }
    var setup: Setup { get { link.role == .none ? prefs.setup : link.setup } set { if link.role == .guest { return }; prefs.setup = newValue; if link.role == .host { link.change(newValue) }; changed() } }
    func pick(_ m: Mode) { click(); var s = setup; if s.mode != m { s.mode = m; s.count = m.counts[0] }; setup = s; fill() }
    /// Bots take the empty seats a game cannot do without.
    func fill() { guard link.role == .none else { return }; let k = prefs.setup.mode.seats; while !k.contains(prefs.slots.count), prefs.slots.count < k.last! { add(1) }; while prefs.slots.count > k.last! { prefs.slots.remove(at: prefs.slots.lastIndex { $0.bot != nil } ?? prefs.slots.count - 1) } }
    func add(_ bot: Int?) { guard prefs.slots.count < 4 else { return }; let c = (0..<8).first { k in !prefs.slots.contains { $0.color == k } } ?? 0; prefs.slots.append(Slot(name: bot.map { Bot.names[$0] + " Bot" } ?? "Player \(prefs.slots.count + 1)", color: c, bot: bot)); changed() }
    /// Who plays when the game starts.
    var lineup: [Slot] { if page != .solo { return prefs.slots }; let me = Slot(name: prefs.online, color: prefs.tint), golf = prefs.setup.mode == .golf; if golf && prefs.level < 0 { return [me] }; let l = max(prefs.level, 0), free = (0..<8).filter { $0 != prefs.tint }; return [me] + (0..<(prefs.setup.mode == .cut ? 2 : 1)).map { Slot(name: Bot.names[$0 == 0 ? l : (l + 1) % 3], color: free[$0], bot: $0 == 0 ? l : (l + 1) % 3) } }
    var ready: Bool { setup.mode.seats.contains(link.role == .none ? lineup.count : link.players.count) }
    var need: String { let s = setup.mode.seats; return "\(setup.mode.name) needs \(s.count == 1 ? "\(s[0])" : s.dropLast().map { "\($0)" }.joined(separator: ", ") + " or \(s.last!)") players" }
    func open(_ p: Page) { click(); note = ""; page = p; if p == .online { link.look() } else { link.stopLooking() }; if p == .local { fill() } }
}
struct Big: ButtonStyle { var on = false, h: CGFloat = 44; @State private var over = false
    func makeBody(configuration c: Configuration) -> some View { c.label.font(plain(min(h * 0.38, 22)).weight(.semibold)).foregroundStyle(on ? .black : .white).padding(.horizontal, h * 0.45).frame(height: h).background(Soft().fill(on ? gold : .white.opacity(over ? 0.20 : 0.10))).scaleEffect(c.isPressed ? 0.97 : 1).contentShape(Rectangle()).onHover { over = $0 }.animation(.easeOut(duration: 0.1), value: over) }
}
/// A wide choice on the first page.
struct Wide: View { var icon: String, title: String, about: String, on = false, go: () -> Void; @State private var over = false
    var body: some View { Button(action: go) { HStack(spacing: 20) { Image(systemName: icon).font(.system(size: 26, weight: .medium)).frame(width: 40); VStack(alignment: .leading, spacing: 1) { Text(title).font(arcade(30)); Text(about).font(plain(15)).opacity(0.7) }; Spacer(); Image(systemName: "chevron.right").opacity(0.5) }.foregroundStyle(on ? .black : .white).padding(.horizontal, 24).frame(width: 440, height: 88).background(Soft(by: 14).fill(on ? gold.opacity(over ? 1 : 0.92) : Color.white.opacity(over ? 0.20 : 0.10))).contentShape(Rectangle()) }.buttonStyle(.plain).onHover { over = $0 } }
}
struct MenuView: View {
    @ObservedObject var m: Menu
    var body: some View { ZStack { if m.look == .menu { LinearGradient(colors: [night.opacity(0.93), night.opacity(0.80), night.opacity(0)], startPoint: .leading, endPoint: UnitPoint(x: 0.85, y: 0.5)); main } else if m.look == .pause { night.opacity(0.65); pause } else { night.opacity(0.35); end } }.frame(maxWidth: .infinity, maxHeight: .infinity).ignoresSafeArea() }
    var main: some View { VStack(alignment: .leading, spacing: 24) {
        if m.page == .home { Spacer(); Text("Silent Pool").font(arcade(92)).foregroundStyle(.white); home; Spacer() } else {
            HStack(spacing: 16) { if m.link.role == .none { Button { m.open(.home) } label: { Image(systemName: "chevron.left") }.buttonStyle(Big()).keyboardShortcut(.cancelAction) }; Text(title).font(arcade(46)).foregroundStyle(.white) }
            switch m.page { case .home: EmptyView(); case .solo: solo; case .local: local; case .online: online; case .how: how; case .settings: settings }; Spacer(minLength: 0) }
        if !m.note.isEmpty { Text(m.note).font(plain(18)).foregroundStyle(gold) } else if m.page == .online, let t = m.link.trouble { Text(t).font(plain(15)).foregroundStyle(dim) }
    }.padding(.horizontal, 70).padding(.vertical, 54).frame(maxWidth: 940, maxHeight: .infinity, alignment: .topLeading).frame(maxWidth: .infinity, alignment: .leading) }
    var title: String { switch m.page { case .home: return ""; case .solo: return "Against the computer"; case .local: return "On this Mac"; case .online: return m.link.role == .none ? "Online" : m.link.role == .host ? "Your game" : "Joined"; case .how: return "How to play"; case .settings: return "Settings" } }
    var home: some View { VStack(alignment: .leading, spacing: 12) {
        Wide(icon: "play.fill", title: "Play", about: "Against the computer", on: true) { m.open(.solo) }; Wide(icon: "globe", title: "Online", about: "Friends anywhere, with a code") { m.open(.online) }; Wide(icon: "person.2.fill", title: "On this Mac", about: "2 to 4 players, taking turns") { m.open(.local) }
        HStack(spacing: 10) { Button("How to play") { m.open(.how) }.buttonStyle(Big()); Button("Settings") { m.open(.settings) }.buttonStyle(Big()); Button("Quit") { NSApp.terminate(nil) }.buttonStyle(Big()) }.padding(.top, 10) } }
    func head(_ s: String) -> some View { Text(s).font(plain(15)).foregroundStyle(dim) }
    func group<V: View>(_ s: String, @ViewBuilder _ v: () -> V) -> some View { VStack(alignment: .leading, spacing: 8) { head(s); HStack(spacing: 8) { v() } } }
    var rules: some View { let s = m.setup; return VStack(alignment: .leading, spacing: 20) {
        VStack(alignment: .leading, spacing: 8) { group("Game") { ForEach([Mode.eight, .nine, .cut, .golf], id: \.self) { k in Button(k.name) { m.pick(k) }.buttonStyle(Big(on: s.mode == k, h: 50)) } }; Text(s.mode.about).font(plain(15)).foregroundStyle(dim) }
        group(s.mode == .golf ? "Tables" : "Racks to win") { ForEach(s.mode.counts, id: \.self) { n in Button("\(n)") { m.click(); m.setup.count = n }.buttonStyle(Big(on: s.count == n)) } }
        group("Room") { ForEach(0..<4) { k in Button { m.click(); m.setup.room = k } label: { HStack(spacing: 8) { Circle().fill(ink(Room.all[k].cloth * 1.6)).overlay(Circle().stroke(.white.opacity(0.4))).frame(width: 15); Text(Room.all[k].name) } }.buttonStyle(Big(on: s.room == k)) } } }.disabled(m.link.role == .guest).opacity(m.link.role == .guest ? 0.65 : 1) }
    var start: some View { HStack(spacing: 18) { Button("Start game") { m.click(); m.go() }.buttonStyle(Big(on: true, h: 62)).disabled(!m.ready).opacity(m.ready ? 1 : 0.4).keyboardShortcut(.defaultAction); if !m.ready { Text(m.need).font(plain(17)).foregroundStyle(gold) } else if m.page == .solo, m.setup.mode == .golf, let b = m.prefs.best[m.setup.count] { Text("Best  \(b == 0 ? "E" : b > 0 ? "+\(b)" : "\(b)")").font(plain(18)).foregroundStyle(gold) } } }
    var you: some View { HStack(spacing: 12) { Dot(c: m.prefs.tint, s: 24) { m.click(); m.prefs.tint = (m.prefs.tint + 1) % 8 }; field("Your name", Binding(get: { m.prefs.online }, set: { m.prefs.online = String($0.prefix(12)) }), 200) } }
    var solo: some View { VStack(alignment: .leading, spacing: 20) { rules; HStack(alignment: .top, spacing: 40) { group("Opponent") { if m.setup.mode == .golf { Button("Nobody") { m.click(); m.prefs.level = -1 }.buttonStyle(Big(on: m.prefs.level < 0)) }; ForEach(0..<3) { k in Button(Bot.names[k]) { m.click(); m.prefs.level = k }.buttonStyle(Big(on: (m.setup.mode == .golf ? m.prefs.level : max(m.prefs.level, 0)) == k)) } }; group("You") { you } }; start } }
    var local: some View { VStack(alignment: .leading, spacing: 20) { rules; group("Players") { ForEach(m.prefs.slots.indices, id: \.self) { i in SlotView(m: m, i: i) } }; if m.prefs.slots.count < 4 { HStack(spacing: 8) { Button("Add player") { m.click(); m.add(nil) }.buttonStyle(Big(h: 38)); ForEach(0..<3) { k in Button("Add \(Bot.names[k])") { m.click(); m.add(k) }.buttonStyle(Big(h: 38)) } } }; start } }
    @ViewBuilder var online: some View { let l = m.link
        if l.role == .none { VStack(alignment: .leading, spacing: 26) { group("You") { you }
            Wide(icon: "plus", title: "Host a game", about: "Get a code to send to friends", on: true) { m.click(); m.note = ""; do { try l.host(name: m.prefs.online, color: m.prefs.tint, setup: m.prefs.setup); l.stopLooking() } catch { m.note = "Could not host: \(error.localizedDescription)" }; m.changed() }
            group("Join with a code") { TextField("Code", text: Binding(get: { m.code }, set: { m.code = String($0.uppercased().prefix(8)) })).textFieldStyle(.plain).font(.custom("Menlo-Bold", size: 26)).foregroundStyle(.white).padding(.horizontal, 16).frame(width: 220, height: 56).background(Soft().fill(.white.opacity(0.12))).onSubmit(join); Button("Join", action: join).buttonStyle(Big(on: m.code.count >= PoolCore.Link.codeSize, h: 56)) }
            if !l.games.isEmpty { group("Nearby") { ForEach(l.games.indices, id: \.self) { i in Button("Join \(l.games[i].name)") { m.click(); if l.games.indices.contains(i) { l.join(l.games[i].end, name: m.prefs.online, color: m.prefs.tint) } }.buttonStyle(Big()) } } } }
        } else { VStack(alignment: .leading, spacing: 20) {
            if l.role == .host { HStack(spacing: 18) { Text(l.code ?? (l.codeTrouble ? "No internet" : "······")).font(.custom("Menlo-Bold", size: 50)).foregroundStyle(gold).textSelection(.enabled); if let c = l.code { Button("Copy") { m.click(); NSPasteboard.general.clearContents(); NSPasteboard.general.setString(c, forType: .string); m.note = "Copied. Send it to your friends" }.buttonStyle(Big()) } } }
            group("Players") { ForEach(l.players) { p in HStack(spacing: 9) { Circle().fill(hue(p.color)).frame(width: 11); Text(p.name).font(plain(18)).foregroundStyle(.white) }.padding(.horizontal, 16).frame(height: 44).background(Soft().fill(.white.opacity(0.10))) }; if l.role == .guest && l.players.isEmpty { Text("Joining…").font(plain(18)).foregroundStyle(.white) }; if l.role == .host { if l.players.count < 4 { Button("Add bot") { m.click(); l.addBot(1) }.buttonStyle(Big()) }; if l.players.contains(where: { $0.bot != nil }) { Button("Remove bot") { m.click(); l.dropBot() }.buttonStyle(Big()) } } }
            rules; HStack(spacing: 14) { if l.role == .host { Button("Start game") { m.click(); l.start() }.buttonStyle(Big(on: true, h: 62)).disabled(!l.canStart).opacity(l.canStart ? 1 : 0.4) } else if !l.players.isEmpty { Text("Waiting for the host to start").font(plain(18)).foregroundStyle(.white) }; Button("Leave") { m.click(); l.stop(); l.look(); m.note = ""; m.changed() }.buttonStyle(Big(h: 62)); if l.role == .host && !l.canStart { Text(l.players.count < 2 ? "Waiting for somebody to join" : m.need).font(plain(17)).foregroundStyle(gold) } } } }
    }
    func join() { m.click(); m.note = "Joining…"; m.link.stopLooking(); m.link.join(code: m.code, name: m.prefs.online, color: m.prefs.tint); m.changed() }
    func field(_ s: String, _ b: Binding<String>, _ w: CGFloat) -> some View { TextField(s, text: b).textFieldStyle(.plain).font(plain(19)).foregroundStyle(.white).padding(.horizontal, 14).frame(width: w, height: 44).background(Soft().fill(.white.opacity(0.12))) }
    func tip(_ i: String, _ a: String, _ b: String) -> some View { HStack(spacing: 20) { Image(systemName: i).font(.system(size: 26)).foregroundStyle(gold).frame(width: 44); VStack(alignment: .leading, spacing: 1) { Text(a).font(plain(20)).foregroundStyle(.white); Text(b).font(plain(16)).foregroundStyle(dim) } } }
    var how: some View { VStack(alignment: .leading, spacing: 20) { tip("arrow.up.and.down", "Pull back, push through", "One finger. Pull further to hit harder."); tip("arrow.left.and.right", "Two fingers aim", "Up and down tilts the view. Go slowly for fine aim."); tip("circle.circle", "Click and slide", "Spin. Double click for the middle."); tip("eye", "Hold Space", "Look from above."); tip("circle.dashed", "B before the break", "Moves the cue ball behind the line.") } }
    func toggle(_ s: String, _ on: Bool, _ f: @escaping () -> Void) -> some View { HStack { Text(s).font(plain(19)).foregroundStyle(.white).frame(width: 200, alignment: .leading); Button(on ? "On" : "Off") { m.click(); f(); m.changed() }.buttonStyle(Big(on: on)) } }
    var settings: some View { VStack(alignment: .leading, spacing: 14) { toggle("Sound", m.prefs.sound) { m.prefs.sound.toggle() }; toggle("Trackpad taps", m.prefs.taps) { m.prefs.taps.toggle() }; HStack(spacing: 8) { Text("Aiming line").font(plain(19)).foregroundStyle(.white).frame(width: 200, alignment: .leading); ForEach(0..<3) { k in Button(["Off", "Short", "Full"][k]) { m.click(); m.prefs.line = k; m.changed() }.buttonStyle(Big(on: m.prefs.line == k)) } } } }
    var pause: some View { VStack(spacing: 18) { Text(m.online ? "Menu" : "Paused").font(arcade(60)).foregroundStyle(.white); settings.padding(.vertical, 10); HStack(spacing: 12) { Button("Resume") { m.click(); m.resume() }.buttonStyle(Big(on: true, h: 56)).keyboardShortcut(.cancelAction); Button("Leave game") { m.click(); m.quit() }.buttonStyle(Big(h: 56)) } } }
    var end: some View { VStack(spacing: 24) { Image(systemName: "trophy.fill").font(.system(size: 54)).foregroundStyle(gold); Text(m.winner).font(arcade(78)).foregroundStyle(.white).shadow(color: .black.opacity(0.7), radius: 12); if let b = m.final_ { if !b.pars.isEmpty { Card(b: b) }; Numbers(b: b); Text("\(b.length / 60) min \(b.length % 60) s").font(plain(15)).foregroundStyle(dim) }
        HStack(spacing: 14) { if !m.online || m.link.role == .host { Button("Rematch") { m.click(); m.again() }.buttonStyle(Big(on: true, h: 60)).keyboardShortcut(.defaultAction) } else { Button("Ask for a rematch") { m.click(); m.ask() }.buttonStyle(Big(on: true, h: 60)) }; Button("Menu") { m.click(); m.quit() }.buttonStyle(Big(h: 60)) }; if !m.note.isEmpty { Text(m.note).font(plain(18)).foregroundStyle(gold) } } }
}
