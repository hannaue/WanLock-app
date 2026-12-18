import SwiftUI

/// 背景の上のグラデーション。設定した色(いつもはワンちゃんの青)そのものをまんなかに、となりの色を左右に入れる。
/// テーマの色を変えると、グラデーションも一緒に変わる
enum HeaderPalette {
    static func colors(_ tint: Color) -> [Color] {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(tint).getHue(&h, saturation: &s, brightness: &b, alpha: &a) else { return [tint] }
        func make(_ dh: CGFloat, _ ds: CGFloat, _ bb: CGFloat) -> Color {
            var hue = (h + dh).truncatingRemainder(dividingBy: 1); if hue < 0 { hue += 1 }
            return Color(hue: Double(hue), saturation: Double(min(1, s * ds)), brightness: Double(bb))
        }
        // 色がほとんどない(白・黒・灰色)ときは、明るさだけ変える
        if s < 0.08 { return [make(0, 1, 0.85), make(0, 1, 0.93), make(0, 1, 0.98)] }
        // まんなかは、選んだ色そのもの
        return [make(-0.07, 0.55, 1), tint, make(0.08, 0.4, 1)]
    }
}

struct HeaderGradient: View {
    @EnvironmentObject var model: StudyModel
    var body: some View {
        if model.state.headerColors?.isEmpty != true {
            LinearGradient(colors: HeaderPalette.colors(model.timerTint), startPoint: .topLeading, endPoint: .topTrailing)
                .frame(height: 360)
                .mask(LinearGradient(colors: [.black, .black.opacity(0.5), .clear], startPoint: .top, endPoint: .bottom))
                .opacity(0.45)
                .allowsHitTesting(false)
        }
    }
}
struct HeaderColorSection: View {
    @EnvironmentObject var model: StudyModel
    var body: some View {
        Section {
            Toggle("背景にテーマの色を使う", isOn: Binding(get: { model.state.headerColors?.isEmpty != true }, set: { value in model.save { $0.headerColors = value ? nil : [] } }))
        } header: { Text("背景") } footer: { Text("テーマの色が入ったグラデーションになります。テーマの色を変えると、一緒に変わります。") }
    }
}
