import SwiftUI
import iStatsCore

/// The search field above a long list: apps, or sensors.
struct PanelSearchField: View {
    let destination: PanelDestination
    let prompt: String
    @Binding var query: String
    let isSearching: FocusState<Bool>.Binding
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let colors = Cutaway.colors(for: destination)
        HStack(spacing: 10) {
            PartIcon.search.view(.search).allowsHitTesting(false)
            TextField("", text: $query)
                // The field draws its own prompt in the colour of its text.
                .background(alignment: .leading) {
                    if query.isEmpty {
                        Text(prompt).cutaway(Cutaway.Typography.body).foregroundStyle(colors.controlText).fixedSize()
                            // A little quieter than the icon, as browsers draw the words of an empty field.
                            .opacity(colorScheme == .dark ? 0.87 : 1)
                            .accessibilityHidden(true)
                    }
                }
                .textFieldStyle(.plain).font(Cutaway.Typography.body.font).foregroundStyle(colors.text).focused(isSearching)
                // Esc clears the field first and then leaves it. The next one closes the panel.
                .onExitCommand { if query.isEmpty { isSearching.wrappedValue = false } else { query = "" } }
                .accessibilityLabel(prompt)
        }
        .foregroundStyle(colors.controlText)
        .padding(.horizontal, 14)
        .frame(height: 34)
        // Behind the field and not around it: on macOS 26 the field keeps the end of a click, and a gesture around it that
        // still waits for that end would take the next click, on a row of the list.
        .background(Capsule(style: .circular).fill(colors.controlFill).contentShape(Capsule()).onTapGesture { isSearching.wrappedValue = true })
    }
}
