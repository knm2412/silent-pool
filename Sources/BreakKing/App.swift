import AppKit
import MetalKit
import SwiftUI
import PoolCore

/// Receives raw fingers and keys. Covers the whole window and draws nothing.
final class TrackpadView: NSView {
    unowned let app: App
    init(_ a: App) { app = a; super.init(frame: .zero); allowedTouchTypes = [.indirect]; wantsRestingTouches = true }
    required init?(coder: NSCoder) { fatalError() }
    override var acceptsFirstResponder: Bool { true }
    private func send(_ e: NSEvent) {
        let on = e.touches(matching: .touching, in: self); var pad = V2(122, 74); if let s = on.first?.deviceSize, s.width > 0 { pad = V2(s.width, s.height) * 25.4 / 72 }       // points, 72 to the inch
        app.touched(on.map { Finger(id: app.fingerID($0.identity), pos: V2($0.normalizedPosition.x, $0.normalizedPosition.y) * pad) }, at: e.timestamp)
    }
    override func touchesBegan(with e: NSEvent) { send(e) }
    override func touchesMoved(with e: NSEvent) { send(e) }
    override func touchesEnded(with e: NSEvent) { send(e) }
    override func touchesCancelled(with e: NSEvent) { send(e) }
    // Swallow ordinary gestures so two-finger moves never scroll or zoom anything.
    override func scrollWheel(with e: NSEvent) {}
    override func magnify(with e: NSEvent) {}
    override func rotate(with e: NSEvent) {}
    override func swipe(with e: NSEvent) {}
    override func smartMagnify(with e: NSEvent) {}
    override func mouseDown(with e: NSEvent) { app.press(true, e.clickCount) }
    override func mouseUp(with e: NSEvent) { app.press(false, 0) }
    override func rightMouseDown(with e: NSEvent) { app.press(true, 1) }
    override func rightMouseUp(with e: NSEvent) { app.press(false, 0) }
    override func keyDown(with e: NSEvent) { app.key(e, true) }
    override func keyUp(with e: NSEvent) { app.key(e, false) }
}
/// Fills the screen without macOS full screen, which would put the game on a Space that swipes can slide away.
final class GameWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func constrainFrameRect(_ r: NSRect, to s: NSScreen?) -> NSRect { r }
}

final class App: NSObject, NSApplicationDelegate, MTKViewDelegate, NSWindowDelegate {
    private var window: GameWindow!, view: MTKView!, pad: TrackpadView!, renderer: Renderer!, menuView: NSView!, hudView: NSView!
    let sound = Sound(), link = PoolCore.Link(); private(set) lazy var menu = Menu(link); let screen = Screen(), gauge = Gauge()
    private(set) var game: Game?; private var paused = false, locked = false, over = false, demo = 0.0, ids: [NSObject: Int] = [:], nextID = 1, pressed = false, fingers: [Finger] = [], held = false, roaming = false
    private var displayLink: CADisplayLink?, watch: Timer?, last = CACurrentMediaTime(), sharp = Sharpness(), frames = 0, counted = CACurrentMediaTime(), busy: NSObjectProtocol?, rates: [Int] = []
    /// --quiet: the real app in a window that cannot be seen, clicked or focused, with bots playing. For checking.
    private let quiet = args.contains("--quiet"); private lazy var store = quiet ? UserDefaults(suiteName: "local.breakking.quiet")! : .standard

    func applicationDidFinishLaunching(_ n: Notification) {
        let bar = NSMenu(), item = NSMenuItem(), sub = NSMenu(); bar.addItem(item); item.submenu = sub; sub.addItem(withTitle: "Quit Silent Pool", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"); let edit = NSMenuItem(), es = NSMenu(title: "Edit"); edit.submenu = es; bar.addItem(edit); es.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"); es.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"); NSApp.mainMenu = bar
        do { renderer = try Renderer() } catch { let a = NSAlert(); a.messageText = "Silent Pool could not start its graphics"; a.informativeText = "\(error)"; a.runModal(); exit(1) }
        menu.prefs = Prefs.load(store); if !menu.prefs.setup.valid { menu.prefs.setup = Setup() }; NSEvent.isMouseCoalescingEnabled = false
        let s = NSScreen.main!; window = GameWindow(contentRect: s.frame, styleMask: [.borderless], backing: .buffered, defer: false); window.title = "Silent Pool"; window.delegate = self; window.isReleasedWhenClosed = false; window.backgroundColor = .black; window.appearance = NSAppearance(named: .darkAqua)
        view = MTKView(frame: .zero, device: renderer.device); view.colorPixelFormat = .bgra8Unorm; view.framebufferOnly = false; view.isPaused = true; view.enableSetNeedsDisplay = false; view.delegate = self; pad = TrackpadView(self); hudView = NSHostingView(rootView: HUDView(s: screen, g: gauge)); menuView = NSHostingView(rootView: MenuView(m: menu)); let c = NSView(); window.contentView = c
        for v in [view!, hudView!, pad!, menuView!] as [NSView] { v.frame = c.bounds; v.autoresizingMask = [.width, .height]; c.addSubview(v) }; hudView.isHidden = true
        menu.changed = { [unowned self] in self.apply() }; menu.click = { [unowned self] in self.sound.play(.click); self.buzz(.generic) }; menu.go = { [unowned self] in self.play() }; menu.resume = { [unowned self] in self.pause(false) }
        menu.ask = { [unowned self] in self.link.send(.say(id: self.link.me, what: 1)); self.menu.note = "Asked for a rematch" }; menu.quit = { [unowned self] in let net = self.game?.link != nil; self.leave(); if net { self.link.stop(); self.link.look(); self.menu.page = .online } }; menu.again = { [unowned self] in if self.game?.link != nil { self.leave(); self.menu.page = .online; self.link.again(); if self.link.canStart { self.link.start() } } else { self.play() } }
        link.changed = { [unowned self] in if !self.link.players.isEmpty { self.menu.note = "" }; self.menu.tick += 1 }; link.heard = { [unowned self] in self.heard($0) }; link.lost = { [unowned self] w in if self.game?.link != nil { self.leave() }; self.menu.note = w; self.menu.page = .online; self.link.look(); self.menu.tick += 1 }
        apply(); startLink(); NotificationCenter.default.addObserver(self, selector: #selector(screenChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // With the screen off nothing asks for frames. A game with others must still go on.
        watch = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in guard let self, CACurrentMediaTime() - self.last > 0.5 else { return }; if self.game?.link != nil { self.game?.step(CACurrentMediaTime() - self.last); self.last = CACurrentMediaTime() }; if CACurrentMediaTime() - self.counted > 3 { self.counted = CACurrentMediaTime(); self.startLink() } }
        if quiet { DispatchQueue.main.asyncAfter(deadline: .now() + 75) { print("quiet: no frames, is the screen asleep?"); exit(2) }; window.alphaValue = 0; window.ignoresMouseEvents = true; window.orderBack(nil); menu.prefs = Prefs(); menu.page = .local; menu.prefs.setup.mode = .golf; menu.prefs.setup.count = 3; menu.prefs.slots = [Slot(name: "Ana", color: 0, bot: 2), Slot(name: "Ben", color: 1, bot: 1), Slot(name: "Cy", color: 2, bot: 0)]; menu.prefs.setup.chaos = args.contains("--chaos"); if args.contains("--nine") { menu.prefs.setup.mode = .nine; menu.prefs.setup.count = 1 }; if let k = opt("--room").flatMap(Int.init) { menu.prefs.setup.room = k }; DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.play() } }
        else { window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); NSApp.presentationOptions = [.autoHideDock, .autoHideMenuBar]; DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.sound.start(); self.sound.enter(self.menu.setup.room) } }
    }
    private func startLink() { displayLink?.invalidate(); displayLink = view.displayLink(target: self, selector: #selector(tick)); displayLink?.add(to: .main, forMode: .common) }
    @objc private func tick() { view.draw() }
    @objc private func screenChanged() { guard let s = window.screen ?? NSScreen.main else { return }; window.setFrame(s.frame, display: true); startLink() }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ n: Notification) { lock(false); link.stop(); if !quiet { menu.prefs.save(store) } }
    func applicationWillResignActive(_ n: Notification) { if game != nil && !over && !quiet { pause(true) } }
    private func apply() { sound.on = menu.prefs.sound && !quiet; sound.level = Float(menu.prefs.volume ?? 1); game?.line = menu.prefs.line; if game == nil { sound.enter(menu.setup.room) }; if !quiet { menu.prefs.save(store) }; menu.tick += 1 }
    private func buzz(_ p: NSHapticFeedbackManager.FeedbackPattern) { if menu.prefs.taps && !quiet { NSHapticFeedbackManager.defaultPerformer.perform(p, performanceTime: .now) } }
    /// Holds the pointer still and out of sight while fingers are playing.
    private func lock(_ on: Bool) {
        guard on != locked, !quiet else { return }; locked = on; let f = window.frame, h = NSScreen.screens.first?.frame.height ?? f.height
        if on { CGWarpMouseCursorPosition(CGPoint(x: f.midX, y: h - f.midY)); CGAssociateMouseAndMouseCursorPosition(0); NSCursor.hide(); window.makeFirstResponder(pad) } else { CGAssociateMouseAndMouseCursorPosition(1); NSCursor.unhide() }
    }

    // MARK: starting and stopping
    private func play() { var s = menu.prefs.setup; s.seed = .random(in: 1...999_999); begin(Game(s, menu.lineup.enumerated().map { Player(id: $0, name: $1.name, color: $1.color, bot: $1.bot, cue: $1.cue ?? 0) }, sound: sound, intro: true)) }
    private func begin(_ g: Game) { game = g; over = false; paused = false; held = !fingers.isEmpty; pressed = false; g.buzz = { [unowned self] in self.buzz($0) }; menu.note = ""; menu.online = g.link != nil; menu.look = .menu; menuView.isHidden = true; hudView.isHidden = false; apply(); if NSApp.isActive { lock(true) }; if busy == nil { busy = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Playing pool") } }
    private func leave() { game = nil; paused = false; over = false; menu.look = .menu; menuView.isHidden = false; hudView.isHidden = true; lock(false); if let b = busy { ProcessInfo.processInfo.endActivity(b); busy = nil } }
    private func pause(_ on: Bool) { guard let g = game, !over else { return }; paused = on; g.tracker.cancel(); g.choose(false); g.keys = []; g.duckKey = false; menu.look = on ? .pause : .menu; menuView.isHidden = !on; lock(!on); held = !on && !fingers.isEmpty; pressed = false }
    private func heard(_ m: Message) { switch m { case .start(let p, let s): link.stopLooking(); begin(Game(s, p, sound: sound, link: link, intro: true)); case .say(let id, 1): if over, let p = link.players.first(where: { $0.id == id }) { menu.note = "\(p.name) wants a rematch" }; case .lobby: if game != nil && over { leave(); menu.page = .online }; menu.tick += 1; default: game?.heard(m) } }
    private func finish(_ g: Game) {
        over = true; lock(false); let m = g.match; menu.final_ = g.board; menu.winner = m.winner.map { w in g.setup.mode == .eight && m.players.count > 2 ? m.players.indices.filter { m.side($0) == w }.map { m.players[$0].name }.joined(separator: " & ").uppercased() + " WIN" : (m.players.count == 1 ? { let n = m.toPar(0); return n == 0 ? "EVEN PAR" : n > 0 ? "\(n) OVER PAR" : "\(-n) UNDER PAR" }() : m.players[w].name.uppercased() + " WINS") } ?? "A TIE"
        if g.setup.mode == .golf, let b = m.players.indices.filter({ m.players[$0].bot == nil && (g.link == nil || m.players[$0].id == link.me) }).map(m.toPar).min() { menu.prefs.best[g.setup.count] = min(menu.prefs.best[g.setup.count] ?? 99, b); apply() }; menu.look = .end; menuView.isHidden = false
    }

    // MARK: fingers and keys
    func fingerID(_ i: NSCopying & NSObjectProtocol) -> Int { let o = i as! NSObject; if let n = ids[o] { return n }; if ids.count > 60 { ids = [:] }; ids[o] = nextID; nextID += 1; return ids[o]! }
    func touched(_ f: [Finger], at t: Double) { fingers = f; if f.isEmpty, held || paused || over { game?.tracker.cancel(); game?.tracker.update([], pressed: false, at: t) }; if held { if f.isEmpty { held = false }; return }; guard let g = game, !paused, !over else { return }; if g.roamer != nil { roaming = true; g.look(f); return }; if roaming { roaming = false; g.look([]); if !f.isEmpty { held = true; return } }; if !(g.mine && g.phase == .aim) { g.tracker.cancel(); held = !f.isEmpty; if f.isEmpty { g.tracker.update([], pressed: false, at: t) }; return }; g.tracker.update(f, pressed: pressed, at: t) }
    func press(_ on: Bool, _ clicks: Int) { pressed = on; guard on, let g = game, !paused, !over else { return }; if clicks > 1 { g.centre() }; if g.placing || g.roamer != nil { pressed = false }; g.click(); g.skip() }
    func key(_ e: NSEvent, _ down: Bool) {
        guard let g = game, !paused, !over else { return }; if e.keyCode == 53 { if down { pause(true) }; return }; if down { g.keys.insert(e.keyCode) } else { g.keys.remove(e.keyCode) }
        if e.keyCode == 49 { if g.chaos { g.duckKey = down } else { g.overhead = down } }; if e.keyCode == 48 { if !down { g.choose(true) } else if !e.isARepeat { g.open() } }; if !down || e.isARepeat { return }
        if let k = [18, 19, 20, 21, 23, 22, 26, 28].firstIndex(of: e.keyCode) { g.take(k); return }
        switch e.keyCode { case 3: g.keyUse(0); case 5: g.keyNext(0); case 43: g.keyUse(1); case 47: g.keyNext(1); case 9: if g.roamer != nil { g.watching.toggle() } else { g.overhead.toggle() }; case 11: g.shift(); case 36: g.click(); g.skip(); case 46: menu.prefs.sound.toggle(); apply(); default: break }
    }

    // MARK: frames
    func mtkView(_ v: MTKView, drawableSizeWillChange s: CGSize) {}
    func draw(in v: MTKView) {
        let now = CACurrentMediaTime(), dt = min(now - last, 0.1); last = now; frames += 1; let f: Frame
        if let g = game { if !paused || g.link != nil { g.step(dt) }; if screen.b != g.board { screen.b = g.board }; if gauge.m != g.meter { gauge.m = g.meter }; f = g.frame(); if g.phase == .over && !over { finish(g) } } else { demo += dt; f = attract(demo, menu.setup) }
        if let d = v.currentDrawable { renderer.renderScale = sharp.scale; renderer.draw(f, into: d.texture) { $0.present(d) } }
        if now - counted >= 1 { let fps = Double(frames) / (now - counted); sharp.step(fps: fps, goal: Double(min(window.screen?.maximumFramesPerSecond ?? 60, 120)), gpu: renderer.gpuMS); frames = 0; counted = now
            if quiet { rates.append(Int(fps)); if over || rates.count > (opt("--for").flatMap(Int.init) ?? 50) { print("quiet: fps \(rates), sharpness \(String(format: "%.2f", sharp.scale)), gpu \(String(format: "%.1f", renderer.gpuMS)) ms, over \(over), shots \(game?.match.shots ?? 0), bonks \(game?.bodies.map(\.bonks) ?? [])"); exit(0) } } }
    }
}
/// The table behind the menu, seen from a slow walk around it.
func attract(_ t: Double, _ s: Setup) -> Frame {
    var q = s; q.seed = 7; q.count = q.mode.counts[0]; let m = Match(q, [Player(id: 0, name: "", color: 0), Player(id: 1, name: "", color: 1), Player(id: 2, name: "", color: 2)]); var f = Frame(); f.time = Float(t); f.room = s.room; let R = Float(Table.R)
    for (i, b) in m.balls.enumerated() where b.state == .on { f.balls.append((i, F3(Float(b.p.x), R, Float(b.p.y)), simd_quatf(angle: Float(i) * 1.3, axis: simd_normalize(F3(1, Float(i % 3), 0.4))))) }; f.posts = m.posts.map { ($0, 0.3 + 0.3 * Float(sin(t * 3))) }
    let a = Float(t) * 0.07 + 0.9, c = F3(0.25, 0, 0), e = c + F3(cos(a) * 1.9, 0.62 + 0.12 * sin(Float(t) * 0.2), sin(a) * 1.45), w = simd_normalize(c - e), side = simd_normalize(simd_cross(w, F3(0, 1, 0))); f.camera = Camera(eye: e, look: c - side * 0.42 + F3(0, 0.05, 0), fov: 50); f.focus = 1.7; return f
}
