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
    var pose: DogPose { .from(values) }
}

/// 表情を決める数字。玉の回転(yaw/pitch)、顔の傾き(rot)、耳の回転(roll)と、部品ごとの値。
struct DogPose: Equatable {
    var yaw = 0.0, pitch = 0.0, rot = 0.0, roll = 0.0
    var values: [String: Double] = [:]

    subscript(_ key: String) -> Double { values[key] ?? 0 }

    /// 正面から見た鼻の位置(fx, fy)を、玉の回転角に直して作る
    static func from(_ v: [String: Double]) -> DogPose {
        let r = DogRenderer.radius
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
        return DogPose(yaw: m(yaw, b.yaw, move), pitch: m(pitch, b.pitch, move), rot: m(rot, b.rot, move),
                       roll: m(roll, b.roll, move), values: v)
    }
}

struct DogFace: View {
    var tint: Color = wanLockBlue
    var animated = false
    var mood: MascotIconMood = .neutral
    /// 状況と関係なく表情を指定したいとき
    var expression: DogExpression? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 押されたところ(そっちを向く)
    @Environment(\.dogLook) private var look
    @Environment(\.scenePhase) private var scenePhase
    @State private var fromPose: DogPose?
    @State private var toExpression: DogExpression?
    @State private var changedAt = Date.distantPast
    /// 表情を切り替えている最中か(止まっている絵のワンちゃんも、切り替えのあいだだけ動かす)
    @State private var transitioning = false
    /// 表示したときの、ぽよんとした動き
    @State private var appeared = false

    private static let duration = 1.5
    private var target: DogExpression { expression ?? mood.dogExpression }

    var body: some View {
        Group {
            if (animated || transitioning) && !reduceMotion && scenePhase == .active {
                TimelineView(.animation) { context in
                    let live = livePose(at: context.date)
                    canvas(pose: live.pose, time: context.date.timeIntervalSinceReferenceDate, progress: live.progress,
                           faceAlpha: live.faceAlpha, live: true)
                }
            } else {
                canvas(pose: target.pose, time: 0, progress: 1, faceAlpha: 1, live: false)
            }
        }
        .scaleEffect(appeared || reduceMotion ? 1 : 0.82)
        .onAppear {
            guard !reduceMotion, !appeared else { return }
            // 表示したとき: 少し小さいところから、ぽよんと出てきて、横を見てから今の顔へ
            withAnimation(.spring(response: 0.55, dampingFraction: 0.55)) { appeared = true }
            var start = target.pose
            start.yaw += 0.35
            start.pitch -= 0.12
            fromPose = start
            toExpression = target
            changedAt = Date()
            transitioning = true
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64((Self.duration + 0.1) * 1_000_000_000))
                if Date().timeIntervalSince(changedAt) >= Self.duration { transitioning = false }
            }
        }
        .onChange(of: look) { _, _ in
            transitioning = true
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64((Self.lookTime + 0.1) * 1_000_000_000))
                if let look, Date().timeIntervalSince(look.at) < Self.lookTime { return }
                if Date().timeIntervalSince(changedAt) >= Self.duration { transitioning = false }
            }
        }
        .onChange(of: target) { _, newValue in
            let now = Date()
            fromPose = livePose(at: now).pose
            toExpression = newValue
            changedAt = now
            transitioning = true
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64((Self.duration + 0.1) * 1_000_000_000))
                if Date().timeIntervalSince(changedAt) >= Self.duration { transitioning = false }
            }
        }
        .accessibilityHidden(true)
    }

    /// 今の表情(切り替えの途中なら、途中の形)
    private func livePose(at date: Date) -> (pose: DogPose, progress: Double, faceAlpha: Double) {
        var result = basePose(at: date)
        // 押されたほうへ、なめらかに顔を向けて、少ししたら戻る
        if let look {
            let t = date.timeIntervalSince(look.at)
            if t >= 0 && t < Self.lookTime {
                let rise = Self.smoother(min(1, t / 0.45))
                let fall = t < 1.6 ? 1 : 1 - Self.smoother((t - 1.6) / (Self.lookTime - 1.6))
                let amount = rise * fall
                result.pose.yaw += look.x * 0.6 * amount
                result.pose.pitch += look.y * 0.4 * amount
            }
        }
        return result
    }
    static let lookTime = 2.9
    private func basePose(at date: Date) -> (pose: DogPose, progress: Double, faceAlpha: Double) {
        let to = (toExpression ?? target).pose
        guard let from = fromPose else { return (to, 1, 1) }
        let k = min(1, max(0, date.timeIntervalSince(changedAt) / Self.duration))
        var pose = from.mixed(to: to, move: Self.settle(k), shape: Self.smoother(k))
        // 玉がころんと回るように、途中で少し横・上を向いてから戻る
        let arc = sin(.pi * Self.smoother(k))
        pose.yaw += 0.22 * arc
        pose.pitch -= 0.08 * arc
        var alpha = 1.0
        // 顔の傾きが大きく変わるときは、くるっと回さずに、ふわっと消えて出てくる(なめらかに)
        if abs(to.rot - from.rot) > 30 {
            pose.rot = k < 0.5 ? from.rot : to.rot
            alpha = Self.smoother(abs(cos(.pi * k)))
        }
        return (pose, k, alpha)
    }

    // ゆっくり動き出して、ゆっくり止まる
    private static func easeInOut(_ k: Double) -> Double {
        k < 0.5 ? 4 * k * k * k : 1 - pow(-2 * k + 2, 3) / 2
    }
    // とてもなめらか(はじめと終わりの速さが0)
    private static func smoother(_ k: Double) -> Double {
        let x = min(1, max(0, k))
        return x * x * x * (x * (x * 6 - 15) + 10)
    }
    // ほんの少し行き過ぎてから止まる(行き過ぎは控えめ)
    private static func settle(_ k: Double) -> Double {
        let c = 0.6, x = k - 1
        return 1 + (c + 1) * x * x * x + c * x * x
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

    private func canvas(pose: DogPose, time: Double, progress: Double, faceAlpha: Double, live: Bool) -> some View {
        let fur = tint, ink = ink
        return Canvas { context, size in
            DogRenderer.draw(in: &context, size: size, pose: pose, time: time, progress: progress,
                             faceAlpha: faceAlpha, live: live, fur: fur, ink: ink)
        }
    }
}

/// WanLock のワンちゃんの色
let wanLockBlue = Color(red: 0.012, green: 0.671, blue: 1.0)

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
    static let bumps: [(CGPoint, Double)] = {
        var seed = 11
        func rnd() -> Double { seed = (seed * 9301 + 49297) % 233280; return Double(seed) / 233280 }
        var list: [(CGPoint, Double)] = [(pt(cx, cy), 445)]
        for i in 0..<20 {
            let a = Double(i) / 20 * .pi * 2 + rnd() * 0.1
            let rr = 405 + rnd() * 25, r = 92 + rnd() * 34
            list.append((pt(cx + cos(a) * rr, cy + sin(a) * rr), r))
        }
        return list
    }()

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
                     progress k: Double, faceAlpha: Double, live: Bool, fur: Color, ink: Color) {
        let scale = min(size.width, size.height) / 1400
        context.translateBy(x: (size.width - 1400 * scale) / 2 + 60 * scale, y: (size.height - 1400 * scale) / 2 + 60 * scale)
        context.scaleBy(x: scale, y: scale)

        // 呼吸のような揺れ、切り替わりの「ぽよん」、ブルブル
        var p = pose
        var hop = 0.0, squash = 0.0, breath = 0.0, wob = 0.0, shake = 0.0, jitter = 0.0
        if live {
            p.yaw += sin(t / 2.3) * 0.035
            p.pitch += sin(t / 3.1) * 0.025
            hop = -sin(k * .pi) * 12
            squash = sin(k * .pi * 2) * 0.012 * (1 - k)
            breath = sin(t * .pi / 2.4)
            wob = sin(t / 0.42)
            shake = sin(t / 0.055) * 3
            let amount = DogSpec.decos.reduce(0.0) { $0 + $1.shake * p[$1.param] }
            jitter = sin(t / 0.032) * amount
        }
        context.translateBy(x: 640 + jitter, y: 1200)
        context.scaleBy(x: 1 - breath * 0.008 + squash, y: 1 + breath * 0.014 - squash)
        context.translateBy(x: -640, y: -1200)

        let heart = p["heart"]

        // 耳(体の後ろ。立ち耳に変形し、玉といっしょに回る)
        var earCtx = context
        earCtx.opacity = 1 - heart
        earCtx.translateBy(x: cx, y: cy)
        earCtx.rotate(by: .degrees(p.roll))
        earCtx.translateBy(x: -cx, y: -cy)
        let up = p["earUp"]
        for (down, upShape) in [(DogSpec.earDownL, DogSpec.earUpL), (DogSpec.earDownR, DogSpec.earUpR)] {
            earCtx.stroke(polyline(smooth(mix(down, upShape, up), 30)), with: .color(fur),
                          style: StrokeStyle(lineWidth: 26, lineCap: .round, lineJoin: .round))
        }

        // ふわふわの体(もぐもぐでほっぺがふくらむ)と、ハートの体
        var body = Path()
        for (c, r) in bumps {
            body.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        }
        let cheek = 200 * p["munch"]
        if cheek > 1 {
            body.addEllipse(in: CGRect(x: 190 - cheek, y: 840 - cheek, width: cheek * 2, height: cheek * 2))
            body.addEllipse(in: CGRect(x: 1010 - cheek, y: 860 - cheek, width: cheek * 2, height: cheek * 2))
        }
        var bodyCtx = context
        bodyCtx.opacity = 1 - heart
        bodyCtx.fill(body, with: .color(fur))
        if heart > 0.01 {
            var heartCtx = context
            heartCtx.opacity = heart
            heartCtx.fill(heartBody, with: .color(heartPink))
        }

        // ---- 部品を描く道具 ----
        let v = View3D(pose: p, hop: hop)
        func strokeStyle(_ w: Double) -> StrokeStyle { StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round) }
        func faceLayer(_ pts: [CGPoint], _ visible: Double, width: Double, fill: Color? = nil, stroke: Color? = nil,
                       closed: Bool = false) {
            guard visible > 0.01, let result = ballPath(pts, v, closed: closed) else { return }
            let (shape, zmin) = result
            var c = context
            c.opacity = min(1, visible) * faceAlpha * max(0, min(1, (zmin - 0.04) / 0.2))   // 玉の端ではふわっと消える
            if let fill { c.fill(shape, with: .color(fill)) }
            if let stroke, width > 0 { c.stroke(shape, with: .color(stroke), style: strokeStyle(width)) }
        }
        func decos(onFace: Bool, under: Bool) {
            for d in DogSpec.decos where d.onFace == onFace && d.under == under {
                let visible = p[d.param]
                guard visible > 0.01 else { continue }
                for s in d.shapes {
                    let fill = color(s.fill, fur: fur, ink: ink), stroke = color(s.stroke, fur: fur, ink: ink)
                    if onFace {
                        faceLayer(s.pts, visible, width: s.width, fill: fill, stroke: stroke, closed: s.closed)
                    } else {
                        var pts = s.pts
                        if d.spin != 0 {
                            let a = t * d.spin, ca = cos(a), sa = sin(a)
                            pts = pts.map { pt(640 + (Double($0.x) - 640) * ca - (Double($0.y) - 700) * sa,
                                               700 + (Double($0.x) - 640) * sa + (Double($0.y) - 700) * ca) }
                        }
                        let shape = polyline(pts, closed: s.closed)
                        var c = context
                        c.opacity = min(1, visible)
                        if let fill { c.fill(shape, with: .color(fill)) }
                        if let stroke, s.width > 0 { c.stroke(shape, with: .color(stroke), style: strokeStyle(s.width)) }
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

        faceLayer(drool(max(0.3, p["drool"]) * (1 + 0.05 * wob)), p["drool"], width: 14, fill: water, stroke: ink, closed: true)
        faceLayer(smooth(el, 12), eyeVisible, width: 22, stroke: ink)
        faceLayer(smooth(er, 12), eyeVisible, width: 22, stroke: ink)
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
/// 押したところへワンちゃんが顔を向ける(中のワンちゃん全部が同じほうを向く)
struct LookOnTap: ViewModifier {
    var action: () -> Void
    @State private var look: DogLook?
    @State private var size: CGSize = .zero
    func body(content: Content) -> some View {
        content
            .environment(\.dogLook, look)
            .background(GeometryReader { g in Color.clear.onAppear { size = g.size }.onChange(of: g.size) { _, s in size = s } })
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { p in
                let w = max(1, size.width), h = max(1, size.height)
                look = DogLook(x: max(-1, min(1, (p.x / w - 0.5) * 2)), y: max(-1, min(1, (p.y / h - 0.5) * 2)), at: Date())
                action()
            }
    }
}
extension View {
    func lookOnTap(_ action: @escaping () -> Void = {}) -> some View { modifier(LookOnTap(action: action)) }
}
