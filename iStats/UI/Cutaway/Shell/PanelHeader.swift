import SwiftUI
import iStatsCore

/// What the header, the menu and the keyboard can ask the panel to do.
struct PanelActions {
    var go: (PanelDestination) -> Void
    var togglePause: () -> Void
    var openSettings: () -> Void
    var togglePin: () -> Void
    var close: () -> Void
    var showHelp: () -> Void
    var openUpdate: () -> Void
    var perform: (PanelQuickAction) -> Void
    var quit: () -> Void
}

/// The panel's name with pause, Settings, pin and the menu, drawn straight on the light.
struct PanelHeader: View {
    let destination: PanelDestination
    let name: String
    let isPaused: Bool
    let isPinned: Bool
    let hasBattery: Bool
    let actions: PanelActions
    @ObservedObject var updates: UpdateManager = .shared

    var body: some View {
        let colors = Cutaway.colors(for: destination)
        HStack(spacing: 2) {
            Text(name).cutaway(Cutaway.Typography.panelTitle).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            HeaderButton(
                icon: isPaused ? .play : .pause, label: isPaused ? "Resume" : "Pause", help: isPaused ? "Resume" : "Pause",
                hover: colors.track, action: actions.togglePause)
            HeaderButton(icon: .gear, style: .headerSettings, label: "Settings", help: "Settings  ⌘,", hover: colors.track, action: actions.openSettings)
            HeaderButton(
                icon: .pin, label: isPinned ? "Unpin" : "Pin", help: isPinned ? "Unpin  ⌘P" : "Pin  ⌘P",
                hover: colors.track, isOn: isPinned, action: actions.togglePin)
                .accessibilityAddTraits(isPinned ? .isSelected : [])
            menu(hover: colors.track)
        }
        .foregroundStyle(colors.text)
        .padding(.leading, 22)
        .padding(.trailing, 10)
        .frame(width: Cutaway.Size.panelWidth, height: Cutaway.Size.header)
        .accessibilityElement(children: .contain)
    }

    private func menu(hover: Color) -> some View {
        let quick = PanelQuickAction.menu(for: destination, hasBattery: hasBattery)
        return Menu {
            if let update = updates.pendingUpdate {
                Button("Update to iStats \(update.version.description)…", action: actions.openUpdate)
                Divider()
            }
            Button(quick.title) { actions.perform(quick) }
            Button(isPaused ? "Resume" : "Pause", action: actions.togglePause)
            Button(isPinned ? "Unpin Panel  ⌘P" : "Pin Panel  ⌘P", action: actions.togglePin)
            Button("Close Panel  ⌘W", action: actions.close)
            Divider()
            Button("Help and Shortcuts  ?", action: actions.showHelp)
            Button("Settings…  ⌘,", action: actions.openSettings)
            Divider()
            Button("Quit iStats  ⌘Q", action: actions.quit)
        } label: {
            HeaderIcon(icon: .more, hover: hover)
                // A menu whose label is all hidden is missing for VoiceOver.
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(updates.pendingUpdate == nil ? "More" : "More, update available")
                .overlay(alignment: .topTrailing) {
                    if updates.pendingUpdate != nil {
                        Circle()
                            .fill(Cutaway.color(light: CutawayPalette.alertDot(dark: false), dark: CutawayPalette.alertDot(dark: true)))
                            .frame(width: 7, height: 7).padding(3)
                    }
                }
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(updates.pendingUpdate == nil ? "More" : "More. An update is available.")
        .accessibilityLabel(updates.pendingUpdate == nil ? "More" : "More, update available")
    }
}

private struct HeaderButton: View {
    let icon: PartIcon
    var style = Cutaway.Icon.header
    let label: String
    let help: String
    let hover: Color
    var isOn = false
    let action: () -> Void

    var body: some View {
        Button(action: action) { HeaderIcon(icon: icon, style: style, hover: hover, isOn: isOn) }
            .buttonStyle(.plain)
            .help(help)
            .accessibilityLabel(label)
    }
}

private struct HeaderIcon: View {
    let icon: PartIcon
    var style = Cutaway.Icon.header
    let hover: Color
    var isOn = false
    @State private var isHovered = false

    var body: some View {
        icon.view(style)
            .frame(width: Cutaway.Size.headerButton, height: Cutaway.Size.headerButton)
            .background(Circle().fill(isOn ? Color(CutawayPalette.pinned) : isHovered ? hover : .clear))
            .contentShape(Circle())
            .onHover { isHovered = $0 }
    }
}
