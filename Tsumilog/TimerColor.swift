import SwiftUI

func selectedTimerColor(_ hex: String?, dark: Bool) -> Color {
    if let hex, let value = UInt32(hex.replacingOccurrences(of: "#", with: ""), radix: 16), hex.replacingOccurrences(of: "#", with: "").count == 6 {
        return Color(red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }
    // WanLock のワンちゃんの青(夜は少し明るく)
    return dark ? Color(red: 0.35, green: 0.78, blue: 1.0) : Color(red: 3.0 / 255, green: 155.0 / 255, blue: 229.0 / 255)
}
func timerColorHex(_ color: Color) -> String? {
    var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
    guard UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
    return String(format: "#%02X%02X%02X", Int((min(1, max(0, red)) * 255).rounded()), Int((min(1, max(0, green)) * 255).rounded()), Int((min(1, max(0, blue)) * 255).rounded()))
}
