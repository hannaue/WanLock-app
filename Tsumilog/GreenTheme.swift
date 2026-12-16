import SwiftUI

/// アプリ全体のテーマの色。設定の「テーマの色」で選んだ色(なければワンちゃんの青)から、
/// 文字・ボタン・円・ワンちゃんの色を作る。ウィジェットからも読めるよう App Group に保存する。
enum ThemeColors {
    static let key = "themeColorHex"
    static let defaults = UserDefaults(suiteName: "group.com.wanlock.app")
    static var hex: String? = defaults?.string(forKey: key)

    static func save(_ value: String?) {
        hex = value
        defaults?.set(value, forKey: key)
    }

    /// 選んだ色(なければワンちゃんの青)
    static var base: UIColor {
        if let hex, let v = UInt32(hex.replacingOccurrences(of: "#", with: ""), radix: 16), hex.replacingOccurrences(of: "#", with: "").count == 6 {
            return UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
        }
        return UIColor(red: 49.0 / 255, green: 176.0 / 255, blue: 1.0, alpha: 1)
    }

    /// 色を白か黒に寄せる(amount 0〜1)
    static func mix(_ color: UIColor, toward other: UIColor, _ amount: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        color.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * amount, green: g1 + (g2 - g1) * amount, blue: b1 + (b2 - b1) * amount, alpha: 1)
    }
}

enum StudyColorScale {
    static func shade(hours: Double, base: UIColor = ThemeColors.base) -> Color {
        let progress = CGFloat(min(1, max(0, hours / 10)))
        let light = ThemeColors.mix(base, toward: .white, 0.80)
        let deep = ThemeColors.mix(base, toward: .black, 0.40)
        return Color(ThemeColors.mix(light, toward: deep, progress))
    }
}

extension Color {
    /// 文字の色(黒。暗い画面では白)
    static var wanText: Color { Color(UIColor.label) }
    /// 控えめな文字の色(灰色)
    static var wanMuted: Color { Color(UIColor.secondaryLabel) }
    /// 画面の背景(うすい灰色)
    static var themePage: Color { Color(UIColor.systemGroupedBackground) }
    /// カードの背景(白)
    static var themeCard: Color { Color(UIColor.secondarySystemGroupedBackground) }
    /// ボタンの背景(テーマの色をうすくしたもの)
    static var themeTint: Color { themeAccent.opacity(0.15) }
    /// グラフで使う同じ系統の色(こい・ふつう・うすい)と、その他の灰色
    static var themeShades: [Color] {
        let base = ThemeColors.base
        return [Color(ThemeColors.mix(base, toward: .black, 0.3)), Color(base), Color(ThemeColors.mix(base, toward: .white, 0.5))]
    }
    static var themeOther: Color { Color(UIColor.systemGray3) }
    /// ボタンなどに使うテーマの色そのもの
    static var themeAccent: Color {
        let base = ThemeColors.base
        return Color(UIColor { trait in
            trait.userInterfaceStyle == .dark ? ThemeColors.mix(base, toward: .white, 0.25) : base
        })
    }
}

private struct GreenNavigationTitle: ViewModifier {
    let title: String
    func body(content: Content) -> some View {
        content.navigationTitle("").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .principal) { Text(title).font(.headline).foregroundStyle(Color.wanText) } }
    }
}
extension View {
    func greenNavigationTitle(_ title: String) -> some View { modifier(GreenNavigationTitle(title: title)) }
}
