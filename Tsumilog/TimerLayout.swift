import Foundation

/// ボタンの場所を確保してから、犬と数字を画面の高さに収める。
struct TimerLayout {
    let dogSize: CGFloat
    let readoutHeight: CGFloat
    let contentHeight: CGFloat
    init(availableHeight: CGFloat, footerPadding: CGFloat) {
        // 科目56、間隔32、アプリ44、操作128、説明20、下部の間隔12。
        let reserved: CGFloat = 56 + 32 + 44 + 128 + 20 + 12 + footerPadding
        let faceBudget = max(0, availableHeight - reserved - 6)
        readoutHeight = min(140, max(64, faceBudget - 150))
        dogSize = min(150, max(80, faceBudget - readoutHeight))
        contentHeight = reserved + 6 + dogSize + readoutHeight
    }
}
