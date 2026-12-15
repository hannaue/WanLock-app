import SwiftUI
#if os(macOS)
import AppKit
#endif

// WanLock のワンちゃん。
// ふわふわの玉(体)に顔を描き、玉ごと回すことで、表情がなめらかに移り変わる。
// 表情・飾りのデータは DogSpec.swift(tools/dog_spec.py から自動で作る)にある。
// 座標はすべて 1280×1280 の絵(いただいたデザイン)の上で考え、表示サイズに合わせて縮める。

extension MascotIconMood {
    /// アプリの状況 → ワンちゃんの表情
    var dogExpression: DogExpression {
        switch self {
        case .neutral: return .normal
        case .focused: return .focus
        case .relaxed: return .drool
        case .happy: return .lookUp
        case .sleepy: return .sleepy
        case .sad: return .tear
        case .proud: return .smug
        }
    }
}

extension DogExpression {
    var pose: DogPose { Self.poses[self] ?? .from(values) }
    /// 毎コマ作り直さないよう、先に作っておく
    private static let poses: [DogExpression: DogPose] = Dictionary(uniqueKeysWithValues: allCases.map { ($0, DogPose.from($0.values)) })
}

/// 表情を決める数字。玉の回転(yaw/pitch)、顔の傾き(rot)、耳の回転(roll)と、部品ごとの値。
struct DogPose: Equatable {
    var yaw = 0.0, pitch = 0.0, rot = 0.0, roll = 0.0
    var values: [String: Double] = [:]

    subscript(_ key: String) -> Double { values[key] ?? 0 }

    /// 正面から見た鼻の位置(fx, fy)を、玉の回転角に直して作る
    static func from(_ v: [String: Double]) -> DogPose {
        let r = DogRenderer.radius
        // 見本ページ(prototype/wanko.html)と同じ位置にする
        let fx = v["fx"] ?? 2, fy = v["fy"] ?? 230
        let pitch = asin(max(-0.95, min(0.95, fy / r)))
        let yaw = asin(max(-0.95, min(0.95, fx / (r * cos(pitch)))))
        var rest = v
        for k in ["fx", "fy", "rot", "roll"] { rest[k] = nil }
        return DogPose(yaw: yaw, pitch: pitch, rot: v["rot"] ?? 0, roll: v["roll"] ?? 0, values: rest)
    }

    /// move: 回転の進み具合 / shape: 部品の進み具合
    func mixed(to b: DogPose, move: Double, shape: Double) -> DogPose {
        func m(_ x: Double, _ y: Double, _ t: Double) -> Double { x + (y - x) * t }
        var v: [String: Double] = [:]
        for k in Set(values.keys).union(b.values.keys) { v[k] = m(self[k], b[k], shape) }
        // 向きは、玉の上をいちばん近い道で回す(横・縦・傾きを別々に動かさない)
        let t = DogTurn.between(DogTurn(yaw: yaw, pitch: pitch, rot: rot), DogTurn(yaw: b.yaw, pitch: b.pitch, rot: b.rot), move).angles
        return DogPose(yaw: t.yaw, pitch: t.pitch, rot: t.rot, roll: m(roll, b.roll, move), values: v)
    }
}

/// 玉の向き(四元数)。2つの向きのあいだを、玉が転がるようになめらかにつなぐ
struct DogTurn {
    var w: Double, x: Double, y: Double, z: Double
    init(w: Double, x: Double, y: Double, z: Double) { self.w = w; self.x = x; self.y = y; self.z = z }
    /// DogRenderer.project と同じ順(傾き → 縦 → 横)
    init(yaw: Double, pitch: Double, rot: Double) {
        let a = yaw / 2, b = -pitch / 2, c = rot * .pi / 360
        let qy = DogTurn(w: cos(a), x: 0, y: sin(a), z: 0)
        let qx = DogTurn(w: cos(b), x: sin(b), y: 0, z: 0)
        let qz = DogTurn(w: cos(c), x: 0, y: 0, z: sin(c))
        self = qy.times(qx).times(qz)
    }
    func times(_ q: DogTurn) -> DogTurn {
        let nw: Double = w * q.w - x * q.x - y * q.y - z * q.z
        let nx: Double = w * q.x + x * q.w + y * q.z - z * q.y
        let ny: Double = w * q.y - x * q.z + y * q.w + z * q.x
        let nz: Double = w * q.z + x * q.y - y * q.x + z * q.w
        return DogTurn(w: nw, x: nx, y: ny, z: nz)
    }
    static func between(_ a: DogTurn, _ b: DogTurn, _ t: Double) -> DogTurn {
        var d: Double = a.w * b.w + a.x * b.x + a.y * b.y + a.z * b.z
        let sign: Double = d < 0 ? -1 : 1
        d = min(1, abs(d))
        let angle = acos(d)
        var ka = 1 - t, kb = t
        if angle > 0.0001 { ka = sin((1 - t) * angle) / sin(angle); kb = sin(t * angle) / sin(angle) }
        kb *= sign
        return DogTurn(w: a.w * ka + b.w * kb, x: a.x * ka + b.x * kb, y: a.y * ka + b.y * kb, z: a.z * ka + b.z * kb)
    }
    var angles: (yaw: Double, pitch: Double, rot: Double) {
        let fx: Double = 2 * (x * z + w * y), fy: Double = 2 * (y * z - w * x), fz: Double = 1 - 2 * (x * x + y * y)
        let ux: Double = 2 * (x * y + w * z), uy: Double = 1 - 2 * (x * x + z * z)
        return (atan2(fx, fz), asin(max(-1, min(1, fy))), atan2(ux, uy) * 180 / .pi)
    }
}

struct DogFace: View {
    var tint: Color = wanLockBlue
    var animated = false
    var mood: MascotIconMood = .neutral
    /// 状況と関係なく表情を指定したいとき
    var expression: DogExpression? = nil
    /// 表示したときの、ぽよんとした動きをするか
    var intro = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 押されたところ(そっちを向く)
    @Environment(\.dogLook) private var look
    @Environment(\.scenePhase) private var scenePhase
    @State private var fromPose: DogPose?
    @State private var toExpression: DogExpression?
    @State private var changedAt = Date.distantPast
    @State private var settleTask: Task<Void, Never>?
    /// 押されたときに、前の「見る向き」から続けて動かすためのずれ
    @State private var lookYaw = 0.0
    @State private var lookPitch = 0.0
    @State private var lookAt = Date.distantPast
    /// 表情を切り替えている最中か(止まっている絵のワンちゃんも、切り替えのあいだだけ動かす)
    @State private var transitioning = false
    /// 表示したときの、ぽよんとした動き
    @State private var appeared = false
    @State private var visible = true

    private static let duration = 1.5
    private var target: DogExpression { expression ?? mood.dogExpression }

    var body: some View {
        Group {
            if (animated || transitioning) && visible && !reduceMotion && scenePhase == .active {
                // 画面が出せるいちばん多いコマ数で(120Hzの画面なら毎秒120コマ)、動画のようになめらかに
                TimelineView(.animation(minimumInterval: 1.0 / 60)) { context in
                    let live = livePose(at: context.date)
                    canvas(pose: live.pose, time: context.date.timeIntervalSinceReferenceDate, progress: live.progress,
                           sway: animated ? 1 : sin(.pi * live.progress), live: true)
                }
            } else {
                // 切り替えが始まる直前も、今の表情のまま(新しい表情が一瞬ぱっと出ないように)
                canvas(pose: basePose(at: Date()).pose, time: 0, progress: 1, sway: 0, live: false)
            }
        }
        // 出てくるときに大きさを変えたり、急に横を向いたりしない(大きさがばらばらに見えるため)
        .onDisappear {
            visible = false
            settleTask?.cancel()
            settleTask = nil
            transitioning = false
        }
        .onAppear {
            visible = true
            // 今の表情を覚えておく(最初の切り替えから、なめらかに変わるように)
            if toExpression == nil { toExpression = target }
            else if toExpression != target { begin(target, at: Date()) }
        }
        .onChange(of: look) { old, new in
            // 押された時刻を基準にする(重ねた2匹のワンちゃんが、まったく同じに動くように)
            let at = new?.at ?? Date()
            let rest = lookOffset(old, at: at)
            lookYaw = rest.yaw
            lookPitch = rest.pitch
            lookAt = at
            transitioning = true
            scheduleSettle()
        }
        .onChange(of: target) { old, newValue in
            if toExpression == nil { toExpression = old }
            begin(newValue, at: Date())
        }
        .accessibilityHidden(true)
    }

    /// 新しい表情へ、今の途中の形のまま、なめらかに続ける(ぱっと変わらないように)
    private func begin(_ newValue: DogExpression, at start: Date) {
        guard toExpression != newValue else { return }
        fromPose = basePose(at: start).pose
        toExpression = newValue
        changedAt = start
        transitioning = true
        scheduleSettle()
    }
    /// 終了待ちは常に1つ。連打前の処理が新しい動きを止めないようにする。
    private func scheduleSettle() {
        settleTask?.cancel()
        let end = max(lookAt.addingTimeInterval(Self.lookTime), changedAt.addingTimeInterval(Self.duration))
        let delay = max(0, end.timeIntervalSinceNow) + 0.05
        settleTask = Task { @MainActor in
            do { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
            catch { return }
            guard !Task.isCancelled, visible else { return }
            settle()
        }
    }
    /// 表情の切り替えも、押したほうを見る動きも、両方終わってから止める
    /// (片方だけ終わったときに止めると、向いていた顔がぱっと正面に戻ってしまう)
    private func settle() {
        let now = Date()
        guard now.timeIntervalSince(lookAt) >= Self.lookTime, now.timeIntervalSince(changedAt) >= Self.duration else { return }
        transitioning = false
    }
    /// 今の表情(切り替えの途中なら、途中の形)
    private func livePose(at date: Date) -> (pose: DogPose, progress: Double) {
        var result = basePose(at: date)
        let offset = lookOffset(look, at: date)
        // 回しすぎると、顔が玉のふちを越えて欠けたり消えたりする。どの表情も止まった形はこの中に収まる
        result.pose.yaw = max(-0.95, min(0.95, result.pose.yaw + offset.yaw))
        result.pose.pitch = max(-0.75, min(0.75, result.pose.pitch + offset.pitch))
        return result
    }
    /// 押されたほうへ、なめらかに顔を向けて、少ししたら戻る(続けて押されても、今の向きから動く)
    private func lookOffset(_ look: DogLook?, at date: Date) -> (yaw: Double, pitch: Double) {
        guard let look else { return (0, 0) }
        let t = date.timeIntervalSince(look.at)
        guard t < Self.lookTime else { return (0, 0) }
        let rise = Self.smoother(t / 0.6)
        let fall = 1 - Self.smoother((t - 1.6) / (Self.lookTime - 1.6))
        let yaw: Double = lookYaw + (look.x * 0.4 - lookYaw) * rise
        let pitch: Double = lookPitch + (look.y * 0.25 - lookPitch) * rise
        return (yaw * fall, pitch * fall)
    }
    static let lookTime = 2.9
    private func basePose(at date: Date) -> (pose: DogPose, progress: Double) {
        let to = (toExpression ?? target).pose
        guard let from = fromPose else { return (to, 1) }
        let k = min(1, max(0, date.timeIntervalSince(changedAt) / Self.duration))
        if k >= 1 { return (to, 1) }
        // 見本ページと同じ: 顔は消さずに、部品の形をなめらかに変えながら、玉がころんと回る
        var pose = from.mixed(to: to, move: Self.smoother(k), shape: Self.smoother(k))
        let arc = sin(.pi * Self.smoother(k))
        pose.yaw += 0.22 * arc
        pose.pitch -= 0.08 * arc
        return (pose, k)
    }

    // とてもなめらか(はじめと終わりの速さが0)
    private static func smoother(_ k: Double) -> Double {
        let x = min(1, max(0, k))
        return x * x * x * (x * (x * 6 - 15) + 10)
    }

    private var ink: Color {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        #if os(macOS)
        guard let color = NSColor(tint).usingColorSpace(.sRGB) else { return .black }
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        #else
        guard UIColor(tint).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return .black }
        #endif
        return red * 0.2126 + green * 0.7152 + blue * 0.0722 < 0.38 ? .white : .black
    }

    private func canvas(pose: DogPose, time: Double, progress: Double, sway: Double, live: Bool) -> some View {
        let fur = tint, ink = ink
        return Canvas { context, size in
            DogRenderer.draw(in: &context, size: size, pose: pose, time: time, progress: progress,
                             sway: sway, live: live, fur: fur, ink: ink)
        }
    }
}

/// WanLock のワンちゃんの色
let wanLockBlue = Color(red: 3.0 / 255, green: 155.0 / 255, blue: 229.0 / 255)

// MARK: - 描画

enum DogRenderer {
    static let radius = 470.0
    static let cx = 630.0, cy = 700.0
    static let water = Color(red: 0.62, green: 0.945, blue: 1.0)
    static let heartPink = Color(red: 0.851, green: 0.333, blue: 0.541)

    private static func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

    /// 点のあいだを曲線でつないで細かくする
    static func smooth(_ pts: [CGPoint], _ n: Int) -> [CGPoint] {
        func at(_ i: Int) -> CGPoint { pts[max(0, min(pts.count - 1, i))] }
        var out: [CGPoint] = []
        for k in 0...n {
            let u = Double(k) / Double(n) * Double(pts.count - 1)
            let i = Int(min(u, Double(pts.count) - 1.0001))
            let t = u - Double(i)
            let p0 = at(i - 1), p1 = at(i), p2 = at(i + 1), p3 = at(i + 2)
            func f(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> Double {
                let a = Double(a), b = Double(b), c = Double(c), d = Double(d)
                return 0.5 * ((2 * b) + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (-a + 3 * b - 3 * c + d) * t * t * t)
            }
            out.append(pt(f(p0.x, p1.x, p2.x, p3.x), f(p0.y, p1.y, p2.y, p3.y)))
        }
        return out
    }

    static func line(_ a: CGPoint, _ b: CGPoint, _ n: Int = 8) -> [CGPoint] {
        (0...n).map { i in
            let t = Double(i) / Double(n)
            return pt(Double(a.x) + Double(b.x - a.x) * t, Double(a.y) + Double(b.y - a.y) * t)
        }
    }

    static func mix(_ a: [CGPoint], _ b: [CGPoint], _ t: Double) -> [CGPoint] {
        guard t != 0 else { return a }
        return zip(a, b).map { p, q in pt(Double(p.x) + Double(q.x - p.x) * t, Double(p.y) + Double(q.y - p.y) * t) }
    }

    /// 点のまん中
    static func center(_ a: [CGPoint]) -> CGPoint {
        guard !a.isEmpty else { return .zero }
        let sx = a.reduce(0.0) { $0 + Double($1.x) }, sy = a.reduce(0.0) { $0 + Double($1.y) }
        return pt(sx / Double(a.count), sy / Double(a.count))
    }
    /// 部品を、まん中から大きくしたり小さくしたりする(透けさせずに出し入れするため)
    static func grown(_ a: [CGPoint], _ g: Double, around c: CGPoint) -> [CGPoint] {
        guard g < 0.999 else { return a }
        return a.map { pt(Double(c.x) + (Double($0.x) - Double(c.x)) * g, Double(c.y) + (Double($0.y) - Double(c.y)) * g) }
    }
    static func shifted(_ a: [CGPoint], dx: Double = 0, dy: Double = 0) -> [CGPoint] {
        guard dx != 0 || dy != 0 else { return a }
        return a.map { pt(Double($0.x) + dx, Double($0.y) + dy) }
    }

    /// "#RRGGBB" / "#RRGGBBAA" / "ink" / "fur" を色に
    static func color(_ name: String?, fur: Color, ink: Color) -> Color? {
        guard let name else { return nil }
        if name == "ink" { return ink }
        if name == "fur" { return fur }
        let hex = name.hasPrefix("#") ? String(name.dropFirst()) : name
        guard let v = UInt64(hex, radix: 16) else { return nil }
        if hex.count == 8 {
            return Color(red: Double(v >> 24 & 255) / 255, green: Double(v >> 16 & 255) / 255,
                         blue: Double(v >> 8 & 255) / 255, opacity: Double(v & 255) / 255)
        }
        return Color(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }

    // ---- 決まった形の部品(鼻の上のまん中が原点) ----
    static let nose = smooth([pt(-26, 2), pt(0, -1), pt(26, 4), pt(16, 30), pt(2, 62), pt(-10, 36), pt(-26, 2)], 30)
    static let tearLine = smooth([pt(-186, -66), pt(-206, -44), pt(-216, -16), pt(-206, 2), pt(-188, 6), pt(-164, -8), pt(-142, -34)], 30)
    static let tearFill = smooth([pt(-186, -66), pt(-206, -44), pt(-216, -16), pt(-206, 2), pt(-188, 6), pt(-164, -8),
                                  pt(-142, -34), pt(-160, -42), pt(-176, -52), pt(-186, -66)], 40)
    static let brows = [line(pt(-6, -160), pt(-10, -122)), line(pt(42, -158), pt(34, -128))]
    static let strainLines = [
        line(pt(-40, -125), pt(-20, -95)), line(pt(-4, -152), pt(6, -122)), line(pt(36, -146), pt(30, -120)),
        line(pt(82, -138), pt(50, -102)), line(pt(-52, 106), pt(-56, 122)), line(pt(-24, 110), pt(-30, 138)),
        line(pt(10, 106), pt(22, 124))
    ]
    static let strainLines2 = [
        line(pt(-78, -64), pt(-46, -75)), line(pt(-64, -38), pt(-54, -43)), line(pt(70, -52), pt(116, -36)),
        line(pt(70, -30), pt(80, -22)), line(pt(-56, -150), pt(-24, -112)), line(pt(-58, 124), pt(-64, 146)),
        line(pt(26, 126), pt(34, 146))
    ]
    static let pout = smooth([pt(-137, -25), pt(-128, -5), pt(-120, 25), pt(-125, 70)], 12)

    /// よだれ: 口の左右の U のつなぎ目(鼻の真下)から、右の U の下に沿って垂れる。len で長さ
    static func drool(_ len: Double) -> [CGPoint] {
        let top = 80.0
        func l(_ y: Double) -> Double { top + (y - top) * len }
        let o = [pt(-4, top), pt(-2, l(140)), pt(0, l(200)), pt(4, l(248)), pt(14, l(286)), pt(38, l(298)), pt(60, l(290)),
                 pt(70, l(250)), pt(68, l(196)), pt(64, l(140)), pt(60, 100), pt(28, 104), pt(-4, top)]
        return smooth(o, 40)
    }

    // ---- 体と耳 ----
    static let heartBody: Path = {
        var path = Path()
        for i in 0...64 {
            let t = 2 * Double.pi * Double(i) / 64
            let x = 640 + 16 * pow(sin(t), 3) * 34
            let y = 600 - (13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t)) * 34
            if i == 0 { path.move(to: pt(x, y)) } else { path.addLine(to: pt(x, y)) }
        }
        path.closeSubpath()
        return path
    }()

    private static func polyline(_ pts: [CGPoint], closed: Bool = false) -> Path {
        var path = Path()
        guard let first = pts.first else { return path }
        path.move(to: first)
        for p in pts.dropFirst() { path.addLine(to: p) }
        if closed { path.closeSubpath() }
        return path
    }

    // ---- 玉の表面に貼って、玉ごと回して映す ----
    private struct View3D { var pose: DogPose; var hop: Double }

    /// 顔(目・鼻・口など黒い線の部分)の大きさ。1 で元の絵と同じ
    static let faceScale = 1.22
    private static func project(_ p: CGPoint, _ v: View3D) -> (CGPoint, Double) {
        let a = Double(p.x) * faceScale / radius, b = Double(p.y) * faceScale / radius
        var x = radius * sin(a) * cos(b), y = radius * sin(b), z = radius * cos(a) * cos(b)
        let r = v.pose.rot * .pi / 180
        (x, y) = (x * cos(r) - y * sin(r), x * sin(r) + y * cos(r))
        let cp = cos(v.pose.pitch), sp = sin(v.pose.pitch)
        (y, z) = (y * cp + z * sp, -y * sp + z * cp)
        let cyw = cos(v.pose.yaw), syw = sin(v.pose.yaw)
        (x, z) = (x * cyw + z * syw, -x * syw + z * cyw)
        return (pt(cx + x, cy + y + v.hop), z / radius)
    }

    private static func ballPath(_ pts: [CGPoint], _ v: View3D, closed: Bool) -> (Path, Double)? {
        var path = Path()
        var pen = false
        var zmin = 1.0
        for p in pts {
            let (q, z) = project(p, v)
            zmin = min(zmin, z)
            if z <= 0.04 {
                pen = false
                if closed { return nil }
                continue
            }
            if pen { path.addLine(to: q) } else { path.move(to: q); pen = true }
        }
        if closed { path.closeSubpath() }
        return (path, zmin)
    }

    static func draw(in context: inout GraphicsContext, size: CGSize, pose: DogPose, time t: Double,
                     progress k: Double, sway: Double, live: Bool, fur: Color, ink: Color) {
        let scale = min(size.width, size.height) / 1400
        context.translateBy(x: (size.width - 1400 * scale) / 2 + 60 * scale, y: (size.height - 1400 * scale) / 2 + 60 * scale)
        context.scaleBy(x: scale, y: scale)

        // 呼吸のような揺れ、切り替わりの「ぽよん」、ブルブル
        var p = pose
        var hop = 0.0, squash = 0.0, breath = 0.0, wob = 0.0, shake = 0.0, jitter = 0.0
        if live {
            p.yaw += sin(t / 2.3) * 0.035 * sway
            p.pitch += sin(t / 3.1) * 0.025 * sway
            // 動き出しと止まりぎわの速さを0に(カクッとしないように)
            let bell: Double = sin(k * .pi) * sin(k * .pi)
            hop = -bell * 12
            squash = bell * sin(k * .pi * 2) * 0.012
            breath = sin(t * .pi / 2.4) * sway
            wob = sin(t / 0.42)
            shake = sin(t / 0.055) * 3
            let amount = DogSpec.decos.reduce(0.0) { $0 + $1.shake * p[$1.param] }
            jitter = sin(t / 0.032) * amount * sway
        }
        context.translateBy(x: 640 + jitter, y: 1200)
        context.scaleBy(x: 1 - breath * 0.008 + squash, y: 1 + breath * 0.014 - squash)
        context.translateBy(x: -640, y: -1200)

        let heart = p["heart"]

        // 耳(体の後ろ。立ち耳に変形し、玉といっしょに回る)
        // ハートに変わるときは、透けずに小さくなって消える
        let bodyGrow = 1 - heart
        var earCtx = context
        earCtx.translateBy(x: cx, y: cy)
        earCtx.scaleBy(x: max(0.001, bodyGrow), y: max(0.001, bodyGrow))
        earCtx.rotate(by: .degrees(p.roll))
        earCtx.translateBy(x: -cx, y: -cy)
        let up = p["earUp"]
        var earL = mix(DogSpec.earDownL, DogSpec.earUpL, up), earR = mix(DogSpec.earDownR, DogSpec.earUpR, up)
        for (name, l, r) in DogSpec.earShapes {
            earL = mix(earL, l, p[name])
            earR = mix(earR, r, p[name])
        }
        for ear in [earL, earR] where bodyGrow > 0.01 {
            earCtx.stroke(polyline(smooth(ear, 30)), with: .color(fur),
                          style: StrokeStyle(lineWidth: 26, lineCap: .round, lineJoin: .round))
        }

        // ふわふわの体(もぐもぐでほっぺがふくらむ)と、ハートの体
        var body = polyline(DogSpec.body, closed: true)
        let cheek = 200 * p["munch"]
        if cheek > 1 {
            body.addEllipse(in: CGRect(x: 190 - cheek, y: 840 - cheek, width: cheek * 2, height: cheek * 2))
            body.addEllipse(in: CGRect(x: 1010 - cheek, y: 860 - cheek, width: cheek * 2, height: cheek * 2))
        }
        if bodyGrow > 0.01 {
            var bodyCtx = context
            bodyCtx.translateBy(x: cx, y: cy)
            bodyCtx.scaleBy(x: bodyGrow, y: bodyGrow)
            bodyCtx.translateBy(x: -cx, y: -cy)
            bodyCtx.fill(body, with: .color(fur))
        }
        if heart > 0.01 {
            var heartCtx = context
            heartCtx.translateBy(x: cx, y: cy)
            heartCtx.scaleBy(x: heart, y: heart)
            heartCtx.translateBy(x: -cx, y: -cy)
            heartCtx.fill(heartBody, with: .color(heartPink))
        }

        // ---- 部品を描く道具 ----
        let v = View3D(pose: p, hop: hop)
        func strokeStyle(_ w: Double) -> StrokeStyle { StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round) }
        func faceLayer(_ pts: [CGPoint], _ visible: Double, width: Double, fill: Color? = nil, stroke: Color? = nil,
                       closed: Bool = false, around: CGPoint? = nil) {
            // 出たり消えたりするときは、透けずに、まん中から大きく・小さくなる
            let g = min(1, visible)
            guard g > 0.02, let result = ballPath(grown(pts, g, around: around ?? center(pts)), v, closed: closed) else { return }
            let (shape, zmin) = result
            var c = context
            c.opacity = max(0, min(1, (zmin - 0.04) / 0.2))   // 玉の端(うしろへ回りこむところ)だけ、ふわっと消える
            // 玉のふちへ回るほど、線も細く(奥へ回りこんで見えるように)
            let thin: Double = 0.6 + 0.4 * max(0, min(1, zmin / 0.7))
            if let fill { c.fill(shape, with: .color(fill)) }
            if let stroke, width > 0 { c.stroke(shape, with: .color(stroke), style: strokeStyle(width * thin * g)) }
        }
        func decos(onFace: Bool, under: Bool) {
            for d in DogSpec.decos where d.onFace == onFace && d.under == under {
                let visible = p[d.param]
                guard visible > 0.02 else { continue }
                // 飾り全体のまん中から、いっしょに大きくなる
                let g = min(1, visible)
                let mid = center(d.shapes.flatMap(\.pts))
                for s in d.shapes {
                    let fill = color(s.fill, fur: fur, ink: ink), stroke = color(s.stroke, fur: fur, ink: ink)
                    if onFace {
                        faceLayer(s.pts, visible, width: s.width, fill: fill, stroke: stroke, closed: s.closed, around: mid)
                    } else {
                        var pts = grown(s.pts, g, around: mid)
                        if d.spin != 0 {
                            let a = t * d.spin, ca = cos(a), sa = sin(a)
                            pts = pts.map { pt(640 + (Double($0.x) - 640) * ca - (Double($0.y) - 700) * sa,
                                               700 + (Double($0.x) - 640) * sa + (Double($0.y) - 700) * ca) }
                        }
                        let shape = polyline(pts, closed: s.closed)
                        if let fill { context.fill(shape, with: .color(fill)) }
                        if let stroke, s.width > 0 { context.stroke(shape, with: .color(stroke), style: strokeStyle(s.width * g)) }
                    }
                }
            }
        }

        decos(onFace: false, under: true)
        decos(onFace: true, under: true)

        // 目(形を混ぜていき、星・サングラス・ハートのときは消える)
        var el = DogSpec.eyeL, er = DogSpec.eyeR
        for (name, l, r) in DogSpec.eyeMorphs {
            el = mix(el, l, p[name])
            er = mix(er, r, p[name])
        }
        let eyeVisible = 1 - (DogSpec.eyesHiddenBy.map { p[$0] }.max() ?? 0)
        var ml = DogSpec.mouthL, mr = DogSpec.mouthR
        for (name, l, r) in DogSpec.mouthMorphs {
            ml = mix(ml, l, p[name])
            mr = mix(mr, r, p[name])
        }
        ml = shifted(ml, dx: p["mouthX"])
        mr = shifted(mr, dx: p["mouthX"])

        if p["drool"] > 0.01 { faceLayer(drool(max(0.3, p["drool"]) * (1 + 0.05 * wob)), p["drool"], width: 14, fill: water, stroke: ink, closed: true) }
        faceLayer(smooth(el, 12), eyeVisible, width: 22 + 10 * p["even"], stroke: ink)
        faceLayer(smooth(er, 12), eyeVisible, width: 22 + 10 * p["even"], stroke: ink)
        faceLayer(shifted(tearFill, dy: wob * 3), p["tear"], width: 0, fill: water, closed: true)
        faceLayer(shifted(tearLine, dy: wob * 3), p["tear"], width: 18, stroke: ink)
        for b in brows { faceLayer(b, p["brow"], width: 18, stroke: ink) }
        for s in strainLines { faceLayer(s, p["strain"], width: 18, stroke: ink) }
        for s in strainLines2 { faceLayer(shifted(s, dx: shake), p["strain2"], width: 18, stroke: ink) }
        faceLayer(pout, p["sulk"], width: 20, stroke: ink)
        faceLayer(shifted(nose, dx: p["noseX"]), 1, width: 12, fill: ink, stroke: ink, closed: true)
        faceLayer(ml, 1, width: 22, stroke: ink)
        faceLayer(mr, 1, width: 22, stroke: ink)

        decos(onFace: true, under: false)
        decos(onFace: false, under: false)
    }
}

/// 押された場所(-1〜1)と時刻。ワンちゃんはそっちを向く
struct DogLook: Equatable { var x: Double; var y: Double; var at: Date }
private struct DogLookKey: EnvironmentKey { static let defaultValue: DogLook? = nil }
extension EnvironmentValues {
    var dogLook: DogLook? {
        get { self[DogLookKey.self] }
        set { self[DogLookKey.self] = newValue }
    }
}
/// 押したときの、ぴょんと跳ねる動き
struct DogHop {
    var sx = 1.0, sy = 1.0, y = 0.0, tilt = 0.0
}
/// 押したところへワンちゃんが顔を向けて、ぴょんと跳ねる(中のワンちゃん全部が同じほうを向く)
struct LookOnTap: ViewModifier {
    var action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var look: DogLook?
    @State private var size: CGSize = .zero
    @State private var hops = 0
    @State private var lastHop = Date.distantPast
    @State private var lastTap = Date.distantPast
    /// 跳ねはじめたときに、押された側(跳ねている途中で向きが変わらないように)
    @State private var side = 1.0
    func body(content: Content) -> some View {
        let jump = max(10, size.height * 0.14)
        content
            .environment(\.dogLook, look)
            .keyframeAnimator(initialValue: DogHop(), trigger: hops) { view, v in
                view.scaleEffect(x: v.sx, y: v.sy, anchor: .bottom)
                    .rotationEffect(.degrees(v.tilt), anchor: .bottom)
                    .offset(y: v.y)
            } keyframes: { _ in
                KeyframeTrack(\.sx) {
                    CubicKeyframe(1.14, duration: 0.10)   // ぎゅっとつぶれる
                    CubicKeyframe(0.90, duration: 0.16)   // のびて跳ぶ
                    CubicKeyframe(1.0, duration: 0.14)
                    CubicKeyframe(1.10, duration: 0.10)   // 着地でつぶれる
                    SpringKeyframe(1.0, duration: 0.40, spring: .bouncy)
                }
                KeyframeTrack(\.sy) {
                    CubicKeyframe(0.84, duration: 0.10)
                    CubicKeyframe(1.12, duration: 0.16)
                    CubicKeyframe(1.0, duration: 0.14)
                    CubicKeyframe(0.90, duration: 0.10)
                    SpringKeyframe(1.0, duration: 0.40, spring: .bouncy)
                }
                KeyframeTrack(\.y) {
                    CubicKeyframe(0, duration: 0.10)
                    CubicKeyframe(-jump, duration: 0.20)
                    CubicKeyframe(0, duration: 0.20)
                    SpringKeyframe(0, duration: 0.40)
                }
                KeyframeTrack(\.tilt) {
                    CubicKeyframe(0, duration: 0.10)
                    CubicKeyframe(7 * side, duration: 0.20)
                    CubicKeyframe(-5 * side, duration: 0.20)
                    CubicKeyframe(3 * side, duration: 0.15)
                    SpringKeyframe(0, duration: 0.30)
                }
            }
            .background(GeometryReader { g in Color.clear.onAppear { size = g.size }.onChange(of: g.size) { _, s in size = s } })
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { p in
                let w = max(1, size.width), h = max(1, size.height)
                let now = Date()
                guard now.timeIntervalSince(lastTap) >= 0.08 else { return }
                lastTap = now
                look = DogLook(x: max(-1, min(1, (p.x / w - 0.5) * 2)), y: max(-1, min(1, (p.y / h - 0.5) * 2)), at: now)
                // 跳ねている途中で続けて押されても、最初から跳ね直さない(がくっと戻って見えるため)
                if !reduceMotion && now.timeIntervalSince(lastHop) > 1.3 {
                    lastHop = now
                    side = (look?.x ?? 0) >= 0 ? 1.0 : -1.0
                    hops += 1
                }
                action()
            }
    }
}
extension View {
    func lookOnTap(_ action: @escaping () -> Void = {}) -> some View { modifier(LookOnTap(action: action)) }
}
