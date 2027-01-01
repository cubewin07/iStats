import SwiftUI
import iStatsCore

/// One pill with a raised selected segment.
struct TabBar: View {
    let category: MetricCategory
    let tabs: [PopoverTab]
    let selected: PopoverTab
    let select: (PopoverTab) -> Void

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let colors = Cutaway.colors(for: .category(category))
        HStack(spacing: 0) {
            ForEach(tabs) { tab in
                let isSelected = tab == selected
                Button { select(tab) } label: {
                    Text(CutawayTabs.title(tab, for: category))
                        .cutaway(isSelected ? Cutaway.Typography.bodyStrong : Cutaway.Typography.bodyMedium)
                        .foregroundStyle(isSelected || contrast == .increased ? colors.text : colors.secondTextOnCard)
                        .lineLimit(1).offset(x: 0.5)
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background {
                            if isSelected {
                                LitShape(
                                    outline: Capsule(style: .circular), fill: colors.selectedTab, top: colors.controlEdgeTop,
                                    ring: contrast == .increased ? colors.text : colors.controlEdgeRing)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .frame(height: Cutaway.Size.tabs)
        .background(CardGround(destination: .category(category), radius: Cutaway.Radius.tabs))
        .padding(.horizontal, Cutaway.Space.cardInset)
        .padding(.top, StageLayout.tabsHeight - Cutaway.Size.tabs)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabs")
    }
}
