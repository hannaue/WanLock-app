import AVFoundation

/// 環境音(雨・波など)。音のファイルは使わず、その場で作って鳴らす。集中のあいだだけ流れる。
enum NoiseKind: String, CaseIterable, Identifiable {
    case off, rain, waves, birds, stream, nature, campfire, library
    var id: String { rawValue }
    var label: String {
        switch self {
        case .off: return "なし"
        case .rain: return "雨"
        case .waves: return "波"
        case .birds: return "小鳥"
        case .stream: return "小川"
        case .nature: return "森"
        case .campfire: return "たき火"
        case .library: return "図書館"
        }
    }
    var symbol: String {
        switch self {
        case .off: return "speaker.slash"
        case .rain: return "cloud.rain"
        case .waves: return "water.waves"
        case .birds: return "bird"
        case .stream: return "drop"
        case .nature: return "leaf"
        case .campfire: return "flame"
        case .library: return "books.vertical"
        }
    }
}

final class NoiseSynth {
    var kind: NoiseKind = .off
    private let rate: Double
    private var t = 0.0
    private var seed: UInt32 = 0x1234_5678
    private var brown = 0.0, pink = [0.0, 0.0, 0.0], low = 0.0, low2 = 0.0
    private var burst = 0.0, burstDecay = 0.0, chirpLeft = 0.0, chirpFreq = 0.0, chirpPhase = 0.0
    init(rate: Double) { self.rate = rate }

    private func white() -> Double {
        seed = seed &* 1_664_525 &+ 1_013_904_223
        return Double(seed) / Double(UInt32.max) * 2 - 1
    }
    private func chance(_ perSecond: Double) -> Bool { (white() + 1) / 2 < perSecond / rate }

    func next() -> Float {
        let w = white()
        brown = (brown + w * 0.02) * 0.998
        pink[0] = 0.997 * pink[0] + w * 0.029
        pink[1] = 0.985 * pink[1] + w * 0.032
        pink[2] = 0.950 * pink[2] + w * 0.048
        let p = (pink[0] + pink[1] + pink[2]) * 0.8
        t += 1 / rate
        var out = 0.0
        switch kind {
        case .off:
            out = 0
        case .rain:
            low += (w - low) * 0.35
            if chance(30) { burst = 0.5 + 0.5 * abs(white()); burstDecay = 0.993 }
            burst *= burstDecay
            out = low * 0.22 + white() * burst * 0.15
        case .waves:
            let swell = pow(0.5 + 0.5 * sin(2 * .pi * t / 9), 2)
            low += (w - low) * (0.02 + 0.12 * swell)
            out = low * (0.15 + 0.9 * swell) + brown * 0.5
        case .stream:
            low += (w - low) * 0.18
            low2 += (low - low2) * 0.5
            out = (low - low2) * 0.9 * (0.8 + 0.2 * sin(2 * .pi * t * 3.1)) + p * 0.12
        case .birds, .nature:
            let wind = kind == .nature ? brown * (0.6 + 0.4 * sin(2 * .pi * t / 13)) * 1.2 : 0
            if chirpLeft <= 0, chance(kind == .birds ? 0.9 : 0.35) { chirpLeft = 0.06 + 0.1 * abs(white()); chirpFreq = 2600 + 1600 * abs(white()) }
            var chirp = 0.0
            if chirpLeft > 0 {
                chirpLeft -= 1 / rate
                chirpPhase += 2 * .pi * (chirpFreq + 900 * sin(2 * .pi * t * 23)) / rate
                chirp = sin(chirpPhase) * min(1, chirpLeft * 40) * 0.16
            }
            out = p * 0.05 + wind + chirp
        case .campfire:
            if chance(7) { burst = 0.6 + 0.4 * abs(white()); burstDecay = 0.985 + 0.01 * abs(white()) }
            burst *= burstDecay
            out = brown * 0.9 + white() * burst * 0.35
        case .library:
            if burst < 0.001, chance(0.08) { burst = 1; burstDecay = 0.99995 }
            burst *= burstDecay
            low += (w - low) * 0.08
            out = p * 0.04 + low * burst * 0.08
        }
        return Float(max(-1, min(1, out)))
    }
}

final class NoisePlayer {
    static let shared = NoisePlayer()
    private let engine = AVAudioEngine()
    private lazy var synth = NoiseSynth(rate: engine.outputNode.outputFormat(forBus: 0).sampleRate > 0 ? engine.outputNode.outputFormat(forBus: 0).sampleRate : 44_100)
    private var node: AVAudioSourceNode?
    private var preview: DispatchWorkItem?

    private func prepare() {
        guard node == nil else { return }
        let synth = self.synth
        let format = AVAudioFormat(standardFormatWithSampleRate: engine.outputNode.outputFormat(forBus: 0).sampleRate > 0 ? engine.outputNode.outputFormat(forBus: 0).sampleRate : 44_100, channels: 1)!
        let source = AVAudioSourceNode(format: format) { _, _, frames, buffers in
            let list = UnsafeMutableAudioBufferListPointer(buffers)
            for frame in 0..<Int(frames) {
                let value = synth.next()
                for buffer in list { buffer.mData?.assumingMemoryBound(to: Float.self)[frame] = value }
            }
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        node = source
    }

    /// 集中中なら選んだ音を流し、それ以外は止める
    func update(noise: String?, playing: Bool) {
        let kind = NoiseKind(rawValue: noise ?? "off") ?? .off
        guard playing, kind != .off else { stop(); return }
        play(kind)
    }
    /// 選ぶ画面での試し聞き(数秒だけ)
    func sample(_ kind: NoiseKind, keepPlaying: Bool) {
        preview?.cancel()
        // 「なし」を選んだら、集中中でもすぐ止める
        guard kind != .off else { stop(); return }
        play(kind)
        guard !keepPlaying else { return }
        let work = DispatchWorkItem { [weak self] in self?.stop() }
        preview = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }
    private func play(_ kind: NoiseKind) {
        prepare()
        synth.kind = kind
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        if !engine.isRunning { try? engine.start() }
    }
    func stop() {
        synth.kind = .off
        if engine.isRunning { engine.pause() }
    }
}

/// タイマーが終わったときの「ポーン」という音。アプリを開いているときは、マナーモードでも鳴らす
final class ChimePlayer {
    static let shared = ChimePlayer()
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var buffer: AVAudioPCMBuffer?

    private func prepare() -> AVAudioPCMBuffer? {
        if let buffer { return buffer }
        let rate = 44_100.0
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let made = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(rate * 1.6)) else { return nil }
        made.frameLength = made.frameCapacity
        let data = made.floatChannelData![0]
        // 高い音、少しおいて低い音(ポーン、ポーン)。だんだん小さくなって消える
        let notes: [(start: Double, freq: Double)] = [(0, 1046.5), (0.45, 784.0)]
        for i in 0..<Int(made.frameLength) {
            let t = Double(i) / rate
            var value = 0.0
            for note in notes where t >= note.start {
                let u = t - note.start
                let attack = min(1, u / 0.01)
                value += sin(2 * .pi * note.freq * u) * attack * exp(-u * 3.2) * 0.35
                value += sin(2 * .pi * note.freq * 2 * u) * attack * exp(-u * 5) * 0.08
            }
            data[i] = Float(max(-1, min(1, value)))
        }
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        buffer = made
        return made
    }

    func play() {
        guard let buffer = prepare() else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        if !engine.isRunning { try? engine.start() }
        player.stop()
        player.scheduleBuffer(buffer, at: nil)
        player.play()
    }
}
