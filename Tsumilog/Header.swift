import SwiftUI

/// 背景の上のグラデーション。ワンちゃんの色として選んだ色(いつもはワンちゃんの青)だけで作る:
/// まんなかに選んだ色そのもの、左右はその色を少し明るくしたもの。色を変えると、一緒に変わる
enum HeaderPalette {
    static func colors(_ tint: Color) -> [Color] {
        let base = UIColor(tint)
        return [Color(ThemeColors.mix(base, toward: .white, 0.35)), tint, Color(ThemeColors.mix(base, toward: .white, 0.55))]
    }
}

struct HeaderGradient: View {
    @EnvironmentObject var model: StudyModel
    var body: some View {
        if model.state.headerColors?.isEmpty != true {
            LinearGradient(colors: HeaderPalette.colors(model.timerTint), startPoint: .topLeading, endPoint: .topTrailing)
                .frame(height: 360)
                .mask(LinearGradient(colors: [.black, .black.opacity(0.5), .clear], startPoint: .top, endPoint: .bottom))
                .opacity(0.5)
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
