import SwiftUI

/// 各タブの見出しを同じ余白・高さで固定し、下の内容に押されてずれないようにする。
struct PageHeader<Actions: View>: View {
    let title: String
    let titleHint: String
    let titleAction: (() -> Void)?
    let actions: Actions
    init(_ title: String, titleHint: String = "", titleAction: (() -> Void)? = nil, @ViewBuilder actions: () -> Actions) {
        self.title = title; self.titleHint = titleHint; self.titleAction = titleAction; self.actions = actions()
    }
    private var label: some View {
        Text(title).font(.largeTitle.bold()).foregroundStyle(Color.wanText).lineLimit(1).minimumScaleFactor(0.7)
    }
    var body: some View {
        HStack(spacing: 8) {
            if let titleAction {
                Button(action: titleAction) { label }.buttonStyle(.plain).accessibilityHint(titleHint)
            } else { label }
            Spacer(minLength: 8)
            HStack(spacing: 8) { actions }
        }
        .foregroundStyle(Color.wanText)
        .padding(.horizontal, 22).padding(.top, 8)
        .frame(height: 64)
        .fixedSize(horizontal: false, vertical: true)
        .layoutPriority(1)
    }
}
