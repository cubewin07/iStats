import SwiftUI
import iStatsCore

/// The widgets in the menu bar as chips. They move by dragging, with the left and right arrow keys, and with the actions of
/// VoiceOver. The menu bar follows once, at the end of a move.
struct MenuBarPieces: View {
    let shown: [MenuBarItemConfig]
    let waiting: [MenuBarItemConfig]
    let hasBattery: Bool
    let store: PreferencesStore
    let coordinator: MetricsCoordinator
    let sight: PreviewSight
    let open: (MetricCategory) -> Void

    private struct Drag: Equatable {
        let id: String
        /// From the corner of the piece to the pointer.
        let grip: CGSize
        var place: CGPoint
        var order: [String]
    }

    private struct Frames: PreferenceKey {
        static let defaultValue = [String: CGRect]()
        static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) { value.merge(nextValue()) { $1 } }
    }

    @State private var drag: Drag?
    @State private var frames = [String: CGRect]()
    @FocusState private var focused: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let space = "pieces"

    private var layout: MenuBarLayout { MenuBarLayout(store: store) }

    private var ordered: [MenuBarItemConfig] {
        guard let drag else { return shown }
        let pieces = Dictionary(shown.map { ($0.id, $0) }) { first, _ in first }, order = drag.order.compactMap { pieces[$0] }
        return order.count == shown.count ? order : shown
    }

    var body: some View {
        SentenceFlow(gap: CGSize(width: 7, height: 7), line: Cutaway.SettingsSize.piece) {
            if shown.isEmpty {
                HStack(spacing: 8) {
                    IStatsIcon().accessibilityHidden(true)
                    Text("One iStats icon").cutaway(Cutaway.Typography.bodyStrong)
                }
                .foregroundStyle(Color(PaletteContrast.white))
                .padding(.horizontal, 14)
                .frame(height: Cutaway.SettingsSize.piece)
                .background(Capsule(style: .circular).fill(Color(CutawayPalette.stageButton)))
            }
            ForEach(ordered) { piece in movable(piece) }
            // They have no place in the menu bar now, so they take no part in its width.
            ForEach(waiting) { piece in
                chip(piece).steppedBack(true, to: 0.5)
                    .transformPreference(PieceWidth.self) { $0 = 0 }
                    .accessibilityElement(children: .contain)
            }
        }
        .coordinateSpace(name: Self.space)
        .onPreferenceChange(Frames.self) { frames in
            MainActor.assumeIsolated { self.frames = frames }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Pieces in your menu bar, from left to right")
    }

    private func movable(_ piece: MenuBarItemConfig) -> some View {
        let isDragged = drag?.id == piece.id, frame = frames[piece.id] ?? .zero
        let offset = drag.map { CGSize(width: $0.place.x - $0.grip.width - frame.minX, height: $0.place.y - $0.grip.height - frame.minY) }
        let index = shown.firstIndex { $0.id == piece.id } ?? 0
        return chip(piece, place: "\(index + 1) of \(shown.count)")
            .overlay { if focused == piece.id { Capsule().inset(by: -3).stroke(Color(PaletteContrast.white), lineWidth: 2) } }
            .offset(isDragged ? offset ?? .zero : .zero)
            // Outside the offset: the place in the row, not that of the pointer.
            .background(GeometryReader { Color.clear.preference(key: Frames.self, value: [piece.id: $0.frame(in: .named(Self.space))]) })
            .zIndex(isDragged ? 1 : 0)
            // A click gives it the keyboard, so that the arrow keys go on from there.
            .onTapGesture { focused = piece.id }
            .gesture(moving(piece))
            .focusable()
            .focused($focused, equals: piece.id)
            .modifier(WithoutFocusEffect())
            .onMoveCommand { direction in
                if direction == .left { layout.move(piece.id, by: -1) }
                if direction == .right { layout.move(piece.id, by: 1) }
            }
            .onDeleteCommand { remove(piece) }
            .help("\(piece.spokenName(hasBattery: hasBattery)). Drag to move it, or press the left and right arrow keys.")
    }

    private func moving(_ piece: MenuBarItemConfig) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.space))
            .onChanged { value in
                let frame = frames[piece.id] ?? .zero
                var next = drag ?? Drag(
                    id: piece.id, grip: CGSize(width: value.startLocation.x - frame.minX, height: value.startLocation.y - frame.minY),
                    place: value.location, order: shown.map(\.id))
                guard next.id == piece.id else { return }
                next.place = value.location
                let order = MenuBarLayout.order(next.order, moving: piece.id, to: value.location, frames: frames)
                let changes = order != next.order
                next.order = order
                withAnimation(changes && !reduceMotion ? .easeOut(duration: 0.15) : nil) { drag = next }
            }
            .onEnded { _ in
                guard let drag else { return }
                layout.order(drag.order)
                focused = drag.id
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) { self.drag = nil }
            }
    }

    /// The next piece gets the keyboard, so that somebody can take out several.
    private func remove(_ piece: MenuBarItemConfig) {
        if focused == piece.id, let index = shown.firstIndex(where: { $0.id == piece.id }) {
            focused = shown.indices.contains(index + 1) ? shown[index + 1].id : shown.dropLast().last?.id
        }
        layout.remove([piece])
    }

    /// - Parameter place: Such as "2 of 5". Nil for a piece that is not in the menu bar now.
    private func chip(_ piece: MenuBarItemConfig, place: String? = nil) -> some View {
        let name = piece.spokenName(hasBattery: hasBattery), category = piece.category.displayName(hasBattery: hasBattery)
        return HStack(spacing: 5) {
            LiveWidget(config: piece, hasBattery: hasBattery, store: store, coordinator: coordinator, sight: sight)
                .accessibilityRepresentation {
                    Text(name)
                        .accessibilityValue(place ?? "Hidden, because you do not watch \(category)")
                        .accessibilityHint(place == nil ? "" : "Actions move it")
                        .accessibilityActions {
                            if place != nil {
                                Button("Move left") { layout.move(piece.id, by: -1) }
                                Button("Move right") { layout.move(piece.id, by: 1) }
                            }
                            Button("Take out") { remove(piece) }
                        }
                }
            Button { remove(piece) } label: {
                PartIcon.cross.view(.removePiece).frame(width: 28, height: 32).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusable(false)
            .help("Take it out of the menu bar")
            .accessibilityLabel("Take out \(name)")
        }
        .foregroundStyle(Color(PaletteContrast.white))
        .padding(.leading, 14)
        .padding(.trailing, 4)
        .frame(height: Cutaway.SettingsSize.piece)
        .background(Capsule(style: .circular).fill(piece.category.widgetFill()))
        .contentShape(Capsule())
        .contextMenu {
            if place != nil {
                Button("Move Left") { layout.move(piece.id, by: -1) }.disabled(shown.first?.id == piece.id)
                Button("Move Right") { layout.move(piece.id, by: 1) }.disabled(shown.last?.id == piece.id)
                Divider()
            }
            Button("Settings for \(category)…") { open(piece.category) }
            Button("Take Out") { remove(piece) }
        }
    }
}
