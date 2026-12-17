import SwiftUI

/// 画面の上の、ふんわりしたグラデーション(設定で色を変えられる)
enum HeaderPresets {
    static let all: [(name: String, colors: [String])] = [
        ("夕焼け", ["#F6B48E", "#F2A7D8", "#C9B6F5"]),
        ("海", ["#7FD8F5", "#6FA8FF", "#B6C8FF"]),
        ("森", ["#A8E6A1", "#6FD3B8", "#B9E8F2"]),
        ("さくら", ["#FFC2D6", "#FFD9E6", "#FFF0F5"]),
        ("ラベンダー", ["#C9B6F5", "#E0C3FC", "#F3E7FF"]),
        ("レモン", ["#FFE07A", "#FFC98B", "#FFE9C7"]),
    ]
    /// いつもの色: テーマの色(はじめはワンちゃんの青)を まんなかに、となりの色を上下に入れる
    static func theme(_ tint: Color) -> [String] {
        var h: CGFloat = 0, sat: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(tint).getHue(&h, saturation: &sat, brightness: &b, alpha: &a) else { return all[1].colors }
        func make(_ dh: CGFloat, _ ds: CGFloat, _ bb: CGFloat) -> String {
            var hue = (h + dh).truncatingRemainder(dividingBy: 1); if hue < 0 { hue += 1 }
            return timerColorHex(Color(hue: Double(hue), saturation: Double(min(1, sat * ds)), brightness: Double(bb))) ?? "#FFFFFF"
        }
        // 色がほとんどない(白・黒・灰色)ときは、明るさだけ変える
        if sat < 0.08 { return [make(0, 1, 0.85), make(0, 1, 0.93), make(0, 1, 0.98)] }
        return [make(-0.07, 0.55, 1), make(0, 0.75, max(0.85, b)), make(0.08, 0.4, 1)]
    }
}

struct HeaderGradient: View {
    @EnvironmentObject var model: StudyModel
    var body: some View {
        let colors = (model.state.headerColors ?? HeaderPresets.theme(model.timerTint)).map(hexColor)
        if !colors.isEmpty {
            // 色の並びは前と同じ。下は背景へゆっくり溶けこませて、途切れないようにする
            LinearGradient(stops: colors.enumerated().map { .init(color: $0.element, location: Double($0.offset) / Double(max(1, colors.count)) * 0.6) },
                           startPoint: .topLeading, endPoint: .bottom)
                .frame(height: 700)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black.opacity(0.9), location: 0.4),
                                             .init(color: .black.opacity(0.45), location: 0.7), .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
                .opacity(0.9)
                .allowsHitTesting(false)
        }
    }
}

/// 設定の「上のグラデーション」
struct HeaderColorSection: View {
    @EnvironmentObject var model: StudyModel
    var current: [String] { model.state.headerColors ?? HeaderPresets.theme(model.timerTint) }
    func binding(_ i: Int) -> Binding<Color> {
        Binding(get: { hexColor(current.indices.contains(i) ? current[i] : "#FFFFFF") }, set: { value in
            var list = current.isEmpty ? HeaderPresets.theme(model.timerTint) : current
            if let hex = timerColorHex(value), list.indices.contains(i) { list[i] = hex }
            model.save { $0.headerColors = list }
        })
    }
    var body: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    // テーマの色(いつもの色)。テーマの色を変えると、ここも一緒に変わる
                    Button { model.save { $0.headerColors = nil } } label: {
                        VStack(spacing: 6) {
                            Circle().fill(LinearGradient(colors: HeaderPresets.theme(model.timerTint).map(hexColor), startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 44, height: 44)
                                .overlay(Circle().stroke(Color.themeAccent, lineWidth: model.state.headerColors == nil ? 3 : 0).padding(-4))
                            Text("テーマの色").font(.caption2)
                        }
                    }.buttonStyle(.plain)
                    ForEach(HeaderPresets.all, id: \.name) { preset in
                        Button { model.save { $0.headerColors = preset.colors } } label: {
                            VStack(spacing: 6) {
                                Circle().fill(LinearGradient(colors: preset.colors.map(hexColor), startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 44, height: 44)
                                    .overlay(Circle().stroke(Color.themeAccent, lineWidth: model.state.headerColors == preset.colors ? 3 : 0).padding(-4))
                                Text(preset.name).font(.caption2)
                            }
                        }.buttonStyle(.plain)
                    }
                    Button { model.save { $0.headerColors = [] } } label: {
                        VStack(spacing: 6) {
                            Circle().stroke(Color.wanMuted, lineWidth: 1.5).frame(width: 44, height: 44)
                                .overlay(Image(systemName: "nosign").foregroundStyle(Color.wanMuted))
                                .overlay(Circle().stroke(Color.themeAccent, lineWidth: current.isEmpty ? 3 : 0).padding(-4))
                            Text("なし").font(.caption2)
                        }
                    }.buttonStyle(.plain)
                }.padding(.vertical, 6)
            }
            if !current.isEmpty {
                ColorPicker("上の色", selection: binding(0), supportsOpacity: false)
                ColorPicker("まんなかの色", selection: binding(1), supportsOpacity: false)
                ColorPicker("下の色", selection: binding(2), supportsOpacity: false)
            }
        } header: { Text("上のグラデーション") } footer: { Text("画面のいちばん上の色です。「テーマの色」は、選んだテーマの色が入ったグラデーションになります。好きな色にも変えられます。") }
    }
}
