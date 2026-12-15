import SwiftUI

/// 開始前・実行中・一時停止で同じ測定方法と高さを使い、数字が急に拡大・縮小しないようにする。
struct TimerReadout: View {
    var seconds: Double
    var maximumMinutes: Int
    var tint: Color
    var body: some View {
        GeometryReader { geometry in
            let reference = String(repeating: "8", count: max(2, String(maximumMinutes).count)) + ":88"
            let font = UIFont.monospacedSystemFont(ofSize: 170, weight: .heavy)
            let measured = (reference as NSString).size(withAttributes: [.font: font])
            let size = min(170, min(170 * (geometry.size.width - 8) / measured.width, 170 * geometry.size.height / font.lineHeight))
            Text(clockText(seconds, hours: false))
                .font(.system(size: max(1, size), weight: .heavy, design: .monospaced))
                .monospacedDigit().lineLimit(1).foregroundStyle(tint)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel("タイマー " + clockText(seconds, hours: false))
        }.frame(height: 140)
    }
}
