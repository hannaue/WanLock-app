import SwiftUI

struct HeaderGradient: View {
    @EnvironmentObject var model: StudyModel
    var body: some View {
        if model.state.headerColors?.isEmpty != true {
            LinearGradient(colors: [Color.themeAccent.opacity(0.20), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 360).allowsHitTesting(false)
        }
    }
}
struct HeaderColorSection: View {
    @EnvironmentObject var model: StudyModel
    var body: some View {
        Section {
            Toggle("背景にテーマの色を使う", isOn: Binding(get: { model.state.headerColors?.isEmpty != true }, set: { value in model.save { $0.headerColors = value ? nil : [] } }))
        } header: { Text("背景") } footer: { Text("背景もテーマの1色に統一されます。") }
    }
}
