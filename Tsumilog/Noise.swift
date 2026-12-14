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

/// 音を作るところ。いつも同じ 48kHz で作る(イヤホンやスピーカーが変わっても、同じ音になるように)
final class NoiseSynth {
    var kind: NoiseKind = .off
    private let rate: Double
    private var t = 0.0
    private var seed: UInt32
    private var brown = 0.0, low = 0.0, low2 = 0.0
    private var pink = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
    private var burst = 0.0, burstDecay = 0.0, chirpLeft = 0.0, chirpFreq = 0.0, chirpPhase = 0.0
    init(rate: Double, seed: UInt32) { self.rate = rate; self.seed = seed }

    /// 前の音の名残りを消す(切り替えたときに、前の音がまざって変な音にならないように)
    func reset() {
        brown = 0; low = 0; low2 = 0; pink = [0, 0, 0, 0, 0, 0, 0]
        burst = 0; burstDecay = 0; chirpLeft = 0; chirpPhase = 0
    }
    /// かたよりのない白い雑音(xorshift)
    private func white() -> Double {
        seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
        return Double(seed) / Double(UInt32.max) * 2 - 1
    }
    private func chance(_ perSecond: Double) -> Bool { (white() + 1) / 2 < perSecond / rate }

    func next() -> Double {
        let w = white()
        brown = (brown + w * 0.02) * 0.998
        // やわらかいピンクの雑音(Paul Kellet の方法)
        pink[0] = 0.99886 * pink[0] + w * 0.0555179
        pink[1] = 0.99332 * pink[1] + w * 0.0750759
        pink[2] = 0.96900 * pink[2] + w * 0.1538520
        pink[3] = 0.86650 * pink[3] + w * 0.3104856
        pink[4] = 0.55000 * pink[4] + w * 0.5329522
        pink[5] = -0.7616 * pink[5] - w * 0.0168980
        let p = (pink[0] + pink[1] + pink[2] + pink[3] + pink[4] + pink[5] + pink[6] + w * 0.5362) * 0.11
        pink[6] = w * 0.115926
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
        return out
    }
}

/// 左右2つの音を少しまぜて、広がりのあるステレオにする。
/// 鳴らしはじめ・止めるとき・音を変えるときは、ふわっと大きく・小さくする(ブツッという音が出ないように)
final class NoiseMixer {
    static let rate = 48_000.0
    private let left = NoiseSynth(rate: rate, seed: 0x1234_5678)
    private let right = NoiseSynth(rate: rate, seed: 0x9E37_79B9)
    /// これから鳴らしたい音(画面の側が変える)
    var wanted: NoiseKind = .off
    private var current: NoiseKind = .off
    private var gain = 0.0
    private let step = 1 / (0.35 * rate)   // 0.35秒で大きく・小さく

    var silent: Bool { current == .off && gain <= 0 }

    func next() -> (Float, Float) {
        if wanted != current {
            // 今の音を小さくしきってから、新しい音にかえる
            gain = max(0, gain - step)
            if gain <= 0 {
                current = wanted
                left.reset(); right.reset()
                left.kind = current; right.kind = current
            }
        } else if current != .off {
            gain = min(1, gain + step)
        }
        let a = left.next(), b = right.next()
        // なめらかにおさえる(大きい音で割れないように)
        func soft(_ x: Double) -> Float { Float(tanh(x * gain * 1.1)) }
        return (soft(a * 0.8 + b * 0.2), soft(b * 0.8 + a * 0.2))
    }
}

final class NoisePlayer {
    static let shared = NoisePlayer()
    private let engine = AVAudioEngine()
    private let mixer = NoiseMixer()
    private var node: AVAudioSourceNode?
    private var preview: DispatchWorkItem?
    private var stopWork: DispatchWorkItem?
    /// 今、鳴らしているはずか(電話やイヤホンの抜き差しのあとに、また鳴らすため)
    private var shouldPlay = false

    private init() {
        let center = NotificationCenter.default
        // イヤホンをつけた・はずした など、音の出口が変わったら、つなぎ直して続ける
        center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in self?.resume() }
        // 電話などで止まったあと、終わったら続ける
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            if let raw, AVAudioSession.InterruptionType(rawValue: raw) == .ended { self?.resume() }
        }
    }

    private func prepare() {
        guard node == nil else { return }
        let mixer = self.mixer
        // 音はいつも 48kHz・ステレオで作り、出口に合わせた変換は AVAudioEngine にまかせる
        let format = AVAudioFormat(standardFormatWithSampleRate: NoiseMixer.rate, channels: 2)!
        let source = AVAudioSourceNode(format: format) { _, _, frames, buffers in
            let list = UnsafeMutableAudioBufferListPointer(buffers)
            for frame in 0..<Int(frames) {
                let (l, r) = mixer.next()
                for (i, buffer) in list.enumerated() {
                    buffer.mData?.assumingMemoryBound(to: Float.self)[frame] = i == 0 ? l : r
                }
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
        stopWork?.cancel()
        prepare()
        shouldPlay = true
        mixer.wanted = kind
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        if !engine.isRunning { engine.prepare(); try? engine.start() }
    }
    private func resume() {
        guard shouldPlay, mixer.wanted != .off else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        if !engine.isRunning { engine.prepare(); try? engine.start() }
    }
    func stop() {
        shouldPlay = false
        mixer.wanted = .off
        // 小さくしきってから止める(ブツッと切れないように)
        stopWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.shouldPlay, self.engine.isRunning else { return }
            self.engine.pause()
        }
        stopWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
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
