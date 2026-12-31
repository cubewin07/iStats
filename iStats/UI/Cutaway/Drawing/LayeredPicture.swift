import AppKit
import SwiftUI
import iStatsCore

/// A picture in three layers (design.md §3): a kept back, the live reading, and a kept front. A new reading
/// changes the live layer only.
struct LayeredPicture<Live: View>: View {
    let art: any PictureArt
    let size: CGSize
    /// Seen for the moment until the first drawing is ready.
    let ground: Color
    var cache: PictureCache = .shared
    @ViewBuilder let live: Live

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.surfaceNeeds) private var needs
    @StateObject private var layers = KeptLayers()

    var body: some View {
        let key = PictureCache.Key(art: art.id, size: size, isDark: colorScheme == .dark, scale: displayScale, needs: needs)
        ZStack(alignment: .topLeading) {
            ground
            if let pictures = layers.pictures {
                KeptImage(image: pictures.back, scale: displayScale)
                live
                if let front = pictures.front {
                    KeptImage(image: front, scale: displayScale).allowsHitTesting(false)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .onAppear { layers.show(art, key, in: cache) }
        .onChange(of: Wanted(key: key, art: art)) { layers.show($0.art, $0.key, in: cache) }
        .onDisappear { layers.hide() }
    }
}

extension EnvironmentValues {
    var surfaceNeeds: SurfaceNeeds { SurfaceNeeds(isSolid: accessibilityReduceTransparency, hasStrongEdges: colorSchemeContrast == .increased) }
}

/// The art travels with its key: on macOS 13 the closure of `onChange` still sees the art of the view before the change.
private struct Wanted: Equatable {
    let key: PictureCache.Key
    let art: any PictureArt

    static func == (a: Wanted, b: Wanted) -> Bool { a.key == b.key }
}

/// Holds the pictures of one view. The old ones stay on screen until the new ones are drawn.
@MainActor
final class KeptLayers: ObservableObject {
    @Published private(set) var pictures: PictureCache.Pictures?
    private var cache: PictureCache?
    private var key: PictureCache.Key?

    func show(_ art: any PictureArt, _ newKey: PictureCache.Key, in newCache: PictureCache) {
        guard newKey != key else { return }
        newCache.use(newKey)
        if let key { cache?.release(key) }
        cache = newCache
        key = newKey
        if let kept = newCache.kept(newKey) {
            pictures = kept
            return
        }
        Task {
            let drawn = await newCache.pictures(of: art, newKey)
            if key == newKey { pictures = drawn }
        }
    }

    func hide() {
        if let key { cache?.release(key) }
        key = nil
        cache = nil
        pictures = nil
    }
}

/// Hands an image to the display system once. SwiftUI never draws it, whatever happens around it.
struct KeptImage: NSViewRepresentable {
    let image: CGImage?
    let scale: CGFloat

    func makeNSView(context: Context) -> KeptImageView { KeptImageView() }

    func updateNSView(_ view: KeptImageView, context: Context) { view.show(image, scale: scale) }
}

final class KeptImageView: NSView {
    private(set) var changeCount = 0
    private var image: CGImage?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Not used on screen, where the layer holds the image. Only for a view that is drawn into a bitmap.
    override func draw(_ dirtyRect: NSRect) {
        guard let image else { return }
        NSGraphicsContext.current?.cgContext.draw(image, in: bounds)
    }

    func show(_ newImage: CGImage?, scale: CGFloat) {
        guard newImage !== image else { return }
        image = newImage
        changeCount += 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contents = newImage
        layer?.contentsScale = scale
        CATransaction.commit()
    }
}

/// Tells whether anybody can see the window: not when it is covered, on another space or the display sleeps.
struct WindowSight: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> SightView { SightView() }
    func updateNSView(_ view: SightView, context: Context) { view.onChange = onChange }

    final class SightView: NSView {
        var onChange: ((Bool) -> Void)?
        private var observer: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            guard let window else { return }
            observer = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.report() }
            }
        }

        private func report() {
            guard let window else { return }
            onChange?(window.occlusionState.contains(.visible))
        }
    }
}
