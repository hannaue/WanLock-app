import SwiftUI

/// 設定とホームで同じ切り替えを使う。
struct HomeSummaryOptions: View {
    @EnvironmentObject var model: StudyModel
    var body: some View {
        VStack(spacing: 12) {
                ForEach(HomeSummary.chartOptions) { option in
                    let selected = model.state.selectedHomeSummary.chartSelection == option
                    Button {
                        model.save { $0.homeSummary = option; $0.homeChoiceConfirmed = true }
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: option.symbol).font(.title2).frame(width: 32)
                            VStack(alignment: .leading, spacing: 6) {
                                Text(option.title).font(.headline)
                                Text(option.detail).font(.subheadline).foregroundStyle(Color.wanMuted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        }
                        .foregroundStyle(Color.wanText).padding(18).frame(maxWidth: .infinity, alignment: .leading)
                        .background(selected ? model.timerTint.opacity(0.14) : Color.focusCard, in: RoundedRectangle(cornerRadius: 24))
                        .overlay(RoundedRectangle(cornerRadius: 24).stroke(selected ? model.timerTint : Color(UIColor.systemGray4), lineWidth: selected ? 2 : 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("home-summary-" + option.rawValue)
                }
        }.padding(3)
    }
}
