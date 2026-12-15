import ManagedSettings
import ManagedSettingsUI
import UIKit
import SwiftUI

/// ブロック中のアプリを開いたときの画面(ワンちゃんと、ひとこと)
final class ShieldConfigurationExtension: ShieldConfigurationDataSource {
    private func state() -> StudyState? {
        guard let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: StudyDisk.group)?.appendingPathComponent("state.json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(StudyState.self, from: data)
    }
    private func theme() -> UIColor {
        let hex = (UserDefaults(suiteName: StudyDisk.group)?.string(forKey: "themeColorHex") ?? "#31B0FF").replacingOccurrences(of: "#", with: "")
        guard hex.count == 6, let v = UInt32(hex, radix: 16) else { return UIColor(red: 49.0 / 255, green: 176.0 / 255, blue: 1, alpha: 1) }
        return UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
    /// 選んだ色のワンちゃん(作れなかったら、いつもの青い絵)
    private static var dogCache: (key: String, image: UIImage)?
    private func dog(_ color: UIColor) -> UIImage? {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        let key = "\(r),\(g),\(b)"
        if let cached = Self.dogCache, cached.key == key { return cached.image }
        let draw: @MainActor () -> Data? = {
            let renderer = ImageRenderer(content: DogFace(tint: Color(uiColor: color), expression: .tear, intro: false).frame(width: 120, height: 120))
            renderer.scale = 3
            return renderer.uiImage?.pngData()
        }
        let data: Data? = Thread.isMainThread ? MainActor.assumeIsolated { draw() } : DispatchQueue.main.sync { MainActor.assumeIsolated { draw() } }
        let image = data.flatMap { UIImage(data: $0, scale: 3) }
        if let image { Self.dogCache = (key, image) }
        return image ?? UIImage(named: "ShieldDog")
    }
    private func make(_ name: String?) -> ShieldConfiguration {
        let now = Date()
        let current = state()
        let locked = current.map { $0.lockout == true && $0.phase(at: now) == "focus" } ?? false
        let quote = Quotes.of(day: now)
        let color = theme()
        let title = name.map { "\($0) はブロック中" } ?? "ブロック中"
        return ShieldConfiguration(
            backgroundBlurStyle: .systemUltraThinMaterialDark,
            backgroundColor: UIColor(red: 0.01, green: 0.03, blue: 0.08, alpha: 0.92),
            icon: dog(color),
            title: .init(text: title, color: .white),
            subtitle: .init(text: "「\(quote.0)」\n\n" + (locked ? "ロックアウト中は解除できません" : "どうしても使うときは、下のボタンから"), color: UIColor(white: 0.8, alpha: 1)),
            primaryButtonLabel: .init(text: "とじる", color: .white),
            primaryButtonBackgroundColor: color,
            secondaryButtonLabel: locked ? nil : .init(text: "ちょっとだけ使う", color: UIColor(white: 0.7, alpha: 1)))
    }
    override func configuration(shielding application: Application) -> ShieldConfiguration { make(application.localizedDisplayName) }
    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration { make(application.localizedDisplayName) }
    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration { make(webDomain.domain) }
    override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration { make(webDomain.domain) }
}
