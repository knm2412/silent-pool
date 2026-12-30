import AVFoundation
import PoolCore

/// Every sound is made in code, once, when the game starts. There are no audio files.
final class Sound {
    enum Clip: CaseIterable { case hit, knock, thud, pocket, post, rack, tick, click, cheer, big, aww, whoosh, smack, win, horn, splash, puff, shutter, squeak }
    private let engine = AVAudioEngine(), format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    private var clips: [Clip: AVAudioPCMBuffer] = [:], players: [AVAudioPlayerNode] = [], next = 0, air: AVAudioPlayerNode?, airs: [Int: AVAudioPCMBuffer] = [:], room: Int?, ready = false
    var on = true { didSet { engine.mainMixerNode.outputVolume = on ? level : 0 } }
    var level: Float = 1 { didSet { engine.mainMixerNode.outputVolume = on ? level : 0 } }

    func start() {
        guard !ready else { return }; ready = true
        for c in Clip.allCases { clips[c] = buffer(Self.make(c)) }; for k in 0..<4 { airs[k] = buffer(Self.inside(k)) }
        for _ in 0..<14 { let p = AVAudioPlayerNode(); engine.attach(p); engine.connect(p, to: engine.mainMixerNode, format: format); players.append(p) }; let a = AVAudioPlayerNode(); engine.attach(a); engine.connect(a, to: engine.mainMixerNode, format: format); air = a; a.volume = 0.5
        do { try engine.start(); players.forEach { $0.play() } } catch { NSLog("No sound: \(error)"); ready = false }; engine.mainMixerNode.outputVolume = on ? level : 0; if let k = room { room = nil; enter(k) }
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in guard let self else { return }; try? self.engine.start(); self.players.forEach { $0.play() }; if let k = self.room { self.room = nil; self.enter(k) } }
    }
    func play(_ c: Clip, _ volume: Double = 1) { guard ready, on, engine.isRunning, volume > 0.02, let b = clips[c] else { return }; let p = players[next]; next = (next + 1) % players.count; p.volume = Float(min(volume, 1)); p.scheduleBuffer(b, at: nil, options: .interrupts); p.play() }
    func enter(_ t: Int) { guard t != room else { return }; room = t; guard ready, engine.isRunning, let a = air, let b = airs[t] else { return }; a.stop(); a.scheduleBuffer(b, at: nil, options: .loops); a.play() }
    private func buffer(_ s: [Float]) -> AVAudioPCMBuffer { let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(s.count))!; b.frameLength = b.frameCapacity; s.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: s.count) }; return b }

    static let rate = 44100.0
    private struct Low { var y = 0.0; mutating func step(_ x: Double, _ hz: Double) -> Double { y += (x - y) * min(hz * 2 * .pi / rate, 1); return y } }
    static func make(_ c: Clip) -> [Float] {
        var r = RNG(17), a = Low(), b = Low(), d = Low(); let tau = 2 * Double.pi
        func fill(_ sec: Double, _ f: (Double) -> Double) -> [Float] { (0..<Int(sec * rate)).map { let t = Double($0) / rate; return Float(tanh(f(t)) * min(1, (sec - t) * 60)) } }
        func w() -> Double { r.next(-1, 1) }
        switch c {
        case .hit: return fill(0.12) { t in sin(tau * 780 * t) * exp(-t * 70) * 0.6 + sin(tau * 320 * t) * exp(-t * 55) * 0.6 + a.step(w(), 2600) * exp(-t * 300) * 1.4 }
        case .knock: return fill(0.09) { t in sin(tau * 2650 * t) * exp(-t * 130) * 0.55 + sin(tau * 4300 * t) * exp(-t * 190) * 0.35 + sin(tau * 1250 * t) * exp(-t * 150) * 0.4 + w() * exp(-t * 900) * 0.5 }
        case .thud: return fill(0.22) { t in sin(tau * 118 * t) * exp(-t * 26) * 0.9 + a.step(w(), 520) * exp(-t * 34) * 1.6 }
        case .pocket: return fill(0.75) { t in var y = 0.0; for (at, g) in [(0.0, 1.0), (0.10, 0.6), (0.19, 0.4)] where t >= at { let q = t - at; y += g * (sin(tau * 175 * q) * exp(-q * 26) + sin(tau * 420 * q) * exp(-q * 48) * 0.6 + a.step(w(), 900) * exp(-q * 60)) }; return y * 0.85 + b.step(w(), 260) * smooth(0.12, 0.25, t) * exp(-(t - 0.12) * 4) * 0.9 }
        case .post: return fill(0.35) { t in sin(tau * 520 * t) * exp(-t * 18) * 0.5 + sin(tau * 1560 * t) * exp(-t * 26) * 0.3 + sin(tau * 95 * t) * exp(-t * 40) * 0.6 }
        case .rack: return fill(0.5) { t in var y = 0.0; for k in 0..<9 { let at = Double(k) * 0.035 + (k % 2 == 0 ? 0.0 : 0.012); if t >= at { let q = t - at; y += sin(tau * (2300 + Double(k * 170 % 700)) * q) * exp(-q * 150) * 0.32 } }; return y }
        case .smack: return fill(0.25) { t in let n = w(); return (n - d.step(n, 700)) * exp(-t * 90) * 1.1 + sin(tau * 150 * t) * exp(-t * 28) * 0.9 }
        case .win: return fill(1.5) { t in var y = 0.0; for (k, hz) in [523.25, 659.25, 783.99, 1046.5, 1318.5].enumerated() { let at = Double(k) * 0.11; if t >= at { let q = t - at; y += (sin(tau * hz * q) + 0.4 * sin(tau * hz * 2 * q) + 0.2 * sin(tau * hz * 3 * q)) * exp(-q * (k == 4 ? 3.0 : 7)) * 0.22 } }; return y }
        case .horn: return fill(0.85) { t in let f = 1 + 0.02 * sin(tau * 5 * t) - 0.25 * exp(-t * 40), e = min(t * 70, 1) * min((0.85 - t) * 14, 1); var y = 0.0; for (hz, g) in [(466.0, 0.5), (587.0, 0.4), (470.5, 0.35)] { let p = (hz * f * t).truncatingRemainder(dividingBy: 1); y += (p * 2 - 1) * g }; return (y + a.step(w(), 3000) * 0.5) * e * 0.9 }
        case .splash: return fill(0.7) { t in let n = w(); var y = (a.step(n, 2600 * exp(-t * 2) + 300) - b.step(n, 240)) * exp(-t * 7) * 2.2; for k in 0..<7 { let at = 0.06 + Double(k) * 0.055, q = t - at; if q > 0 { y += sin(tau * (420 + Double(k * 137 % 400) + 900 * q) * q) * exp(-q * 45) * 0.22 } }; return y }
        case .puff: return fill(0.6) { t in a.step(w(), 900) * min(t * 40, 1) * exp(-t * 7) * 2.4 }
        case .shutter: return fill(0.5) { t in var y = 0.0; for at in [0.0, 0.085] where t >= at { let q = t - at; y += (w() * exp(-q * 260) + sin(tau * 1900 * q) * exp(-q * 130) * 0.5) * 0.8 }; return y + sin(tau * (5200 + 3600 * t) * t) * 0.05 * smooth(0.10, 0.16, t) * exp(-t * 5) }
        case .squeak: return fill(0.32) { t in let u = t / 0.32, hz = 900 + 700 * sin(u * .pi) + 60 * sin(tau * 38 * t); d.y += hz / rate; let p = d.y.truncatingRemainder(dividingBy: 1); return a.step(p < 0.35 ? 1 : -0.6, 4200) * sin(u * .pi) * 0.5 }
        case .tick: return fill(0.03) { t in sin(tau * 2100 * t) * exp(-t * 220) * 0.16 }
        case .click: return fill(0.09) { t in sin(tau * 880 * t) * exp(-t * 60) * 0.22 + sin(tau * 1320 * t) * exp(-t * 80) * 0.14 }
        case .whoosh: return fill(0.35) { t in let u = t / 0.35, n = w(), hz = 400 + 2200 * sin(u * .pi); return (a.step(n, hz) - b.step(n, hz * 0.35)) * sin(u * .pi) * 0.7 }
        case .cheer, .big:       // a crowd: hundreds of claps, and for the big moments voices as well
            let sec = c == .big ? 3.4 : 1.9, n = Int(sec * rate); var y = [Double](repeating: 0, count: n); let claps = c == .big ? 620 : 210
            for _ in 0..<claps { let at = r.next(0, 1), k = Int(at * at * 0.15 * rate + at * (sec - 0.25) * rate), g = r.next(0.04, 0.16) * (1 - 0.75 * at), hz = r.next(900, 2100); var l = Low(), h = Low(); for i in 0..<900 where k + i < n { let x = w(); y[k + i] += (l.step(x, hz * 1.6) - h.step(x, hz * 0.6)) * g * exp(-Double(i) / 160) * 3 } }
            if c == .big { for _ in 0..<26 { let f = r.next(170, 420), at = r.next(0, 0.35), long = r.next(1.2, 2.6), up = r.next(1.1, 1.5), g = r.next(0.010, 0.022); var ph = r.next(0, 6), l = Low(); for i in 0..<Int(long * rate) { let t = Double(i) / rate, k = Int(at * rate) + i; guard k < n else { break }; ph += tau * f * (1 + (up - 1) * smooth(0, 0.35, t) - 0.12 * t / long) * (1 + 0.012 * sin(t * 34)) / rate; let v = l.step(sin(ph) + 0.6 * sin(2 * ph) + 0.5 * sin(3 * ph) + 0.35 * sin(4 * ph) + 0.25 * sin(5 * ph), 1500); y[k] += v * g * sin(min(t / long, 1) * .pi) * 2.2 } } }
            return y.enumerated().map { Float(tanh($1) * min(1, Double(n - $0) / rate * 2)) }
        case .aww:
            let n = Int(1.2 * rate); var y = [Double](repeating: 0, count: n); for _ in 0..<18 { let f = r.next(140, 330), at = r.next(0, 0.12); var ph = r.next(0, 6), l = Low(); for i in 0..<Int(1.0 * rate) { let t = Double(i) / rate, k = Int(at * rate) + i; guard k < n else { break }; ph += tau * f * (1 - 0.22 * t) / rate; y[k] += l.step(sin(ph) + 0.5 * sin(2 * ph) + 0.3 * sin(3 * ph), 800) * 0.035 * sin(t * .pi) } }; return y.map { Float(tanh($0)) }
        }
    }
    /// A quiet loop for each room: people talking, and a slow bass line behind them.
    static func inside(_ k: Int) -> [Float] {
        let beat = [0.5, 0.75, 0.68, 0.6][k], sec = beat * 32, n = Int(sec * rate); var r = RNG(8 + k), a = Low(), b = Low(), y = [Double](repeating: 0, count: n); let tau = 2 * Double.pi
        for i in 0..<n { let s = Double(i) / rate, w = r.next(-1, 1), slow = 0.6 + 0.4 * sin(tau * s / sec * 3) * sin(tau * s / sec * 5 + 1); y[i] = (a.step(w, 620) - b.step(w, 170)) * 0.035 * slow }
        let roots = [[45, 45, 41, 43], [43, 48, 43, 50], [46, 43, 39, 41], [48, 45, 50, 43]][k], walk = [[0, 0, 12, 0, 7, 0, 10, 12], [0, 4, 7, 9, 10, 9, 7, 4], [0, 7, 10, 14, 12, 10, 7, 3], [0, 4, 7, 9, 12, 9, 7, 4]][k]
        func note(_ at: Double, _ m: Int, _ long: Double, _ g: Double, _ soft: Bool) { let f = 440 * pow(2, Double(m - 69) / 12), s0 = Int(at * rate); for i in 0..<Int(long * rate) { let t = Double(i) / rate, e = min(t * (soft ? 12 : 90), 1) * exp(-t * (soft ? 1.8 : 4)) * min(1, (long - t) * 30); y[(s0 + i) % n] += (sin(tau * f * t) + (soft ? 0.25 : 0.45) * sin(tau * 2 * f * t) + 0.12 * sin(tau * 3 * f * t)) * e * g } }
        for bar in 0..<8 { let o = roots[bar / 2]; for q in 0..<8 { let at = (Double(bar) * 4 + Double(q) / 2 + (k > 0 && q % 2 == 1 ? 0.12 : 0)) * beat; note(at, o + walk[q] - 12, beat * 0.55, 0.075, false); if q % 2 == 1 { let s0 = Int(at * rate); var h = Low(); for i in 0..<1600 { let w = r.next(-1, 1); y[(s0 + i) % n] += (w - h.step(w, 6000)) * exp(-Double(i) / 260) * 0.022 } } }; for c in (k == 0 ? [0, 3, 7, 10] : [0, 4, 7, 10]) { note((Double(bar) * 4 + (bar % 2 == 0 ? 0 : 1.5)) * beat, o + 12 + c, beat * 2.6, 0.017, true) } }
        return y.map { Float(tanh($0)) }
    }
}
