import AppKit
import SwiftUI
import XCTest
@testable import iStats
@testable import iStatsCore

/// The sentence controls by keyboard, by mouse and as VoiceOver sees them (task 10.18, ADR 0011).
@MainActor
final class SettingsControlTests: XCTestCase {
    final class Values: ObservableObject {
        @Published var seconds = 2.0
        @Published var isOn = false
        @Published var limit = 80.0
        @Published var presses = 0
    }

    private struct Sample: View {
        @ObservedObject var values: Values
        var body: some View {
            SettingsCard {
                SentenceRow {
                    SentenceText("Refresh every", isSpoken: false)
                    PillMenu("Refresh every", selection: $values.seconds, options: [.init(1, "1 second"), .init(2, "2 seconds"), .init(5, "5 seconds")])
                }
                SentenceRow("Pause now", option: .pauseMonitoring, isOn: $values.isOn)
                SentenceRow {
                    SentenceText("Tell me above", isSpoken: false)
                    PillStepper("CPU limit", value: $values.limit, in: 50...100, step: 5) { "\(Int($0))%" }
                }
                SentenceRow("Source", option: .sourceCode, button: "Open", spoken: "Open the source") { values.presses += 1 }
            }
            .padding(20)
            .frame(width: 600, height: 340)
        }
    }

    // MARK: - VoiceOver

    func testVoiceOverFindsRealControls() throws {
        let values = Values(), window = SettingsWindowProbe.window(Sample(values: values), size: CGSize(width: 600, height: 340))
        defer { SettingsWindowProbe.close(window) }
        let elements = try SettingsWindowProbe.elements(in: window, atLeast: 4)

        let menu = try XCTUnwrap(elements.first { $0.name == "Refresh every, 2 seconds" }, "\(elements)")
        XCTAssertTrue([.popUpButton, .menuButton, .button].contains(menu.role), menu.role.rawValue)

        let toggle = try XCTUnwrap(elements.first { $0.name == "Pause now" }, "\(elements)")
        XCTAssertEqual(toggle.role, .checkBox)
        XCTAssertEqual(toggle.subrole, .switch)
        XCTAssertEqual(toggle.value, "0")
        _ = toggle.press()
        SettingsWindowProbe.pause(0.1)
        XCTAssertTrue(values.isOn)

        let stepper = try XCTUnwrap(elements.first { $0.name == "CPU limit" }, "\(elements)")
        XCTAssertEqual(stepper.value, "80%")
        XCTAssertEqual(stepper.role, .slider)
        stepper.perform("accessibilityPerformIncrement")
        SettingsWindowProbe.pause(0.05)
        XCTAssertEqual(values.limit, 85)
        stepper.perform("accessibilityPerformDecrement")
        SettingsWindowProbe.pause(0.05)
        XCTAssertEqual(values.limit, 80)

        let button = try XCTUnwrap(elements.first { $0.name == "Open the source" }, "\(elements)")
        XCTAssertEqual(button.role, .button)
        XCTAssertTrue(button.press())
        XCTAssertEqual(values.presses, 1)

        XCTAssertFalse(elements.contains { $0.name == "Tell me above" }, "The pill beside it says so")
        XCTAssertTrue(elements.contains { $0.name == "Source" || $0.value == "Source" })
    }

    // MARK: - Keyboard

    /// Tab stops at buttons, switches and menus only while "Keyboard navigation" is on in System Settings, and nothing in a
    /// test process turns that on (tried: defaults, launch argument, the getter of `NSApplication`). An ordinary SwiftUI
    /// button is passed by as well. So this covers what the controls do themselves; Tab is in the list for the owner.
    func testTabReachesTheStepperAndTheArrowKeysChangeIt() {
        let values = Values(), window = SettingsWindowProbe.window(Sample(values: values), size: CGSize(width: 600, height: 340))
        defer { SettingsWindowProbe.close(window) }
        SettingsWindowProbe.pause(0.2)
        SettingsWindowProbe.press(window, "\t", 48)
        for (key, code, limit) in [("\u{F700}", 126, 85), ("\u{F703}", 124, 90), ("\u{F701}", 125, 85), ("\u{F702}", 123, 80)] as [(String, UInt16, Double)] {
            SettingsWindowProbe.press(window, key, code)
            XCTAssertEqual(values.limit, limit)
        }
    }

    /// The menu itself is caught before it opens: it would lie on the desktop and wait for the user.
    func testAPillOpensARealMenuWithEveryValue() throws {
        let values = Values(), window = SettingsWindowProbe.window(Sample(values: values), size: CGSize(width: 600, height: 340))
        defer { SettingsWindowProbe.close(window) }
        SettingsWindowProbe.pause(0.2)
        let menu = try SettingsWindowProbe.menu(choosing: "5 seconds") {
            SettingsWindowProbe.click(window, 20 + 22 + Cutaway.Typography.sentence.width(of: "Refresh every") + 30, 170 - 59 * 1.5)
        }
        XCTAssertEqual(menu.titles, ["1 second", "2 seconds", "5 seconds"])
        XCTAssertEqual(menu.checked, ["2 seconds"])
        XCTAssertEqual(values.seconds, 5)
    }

    // MARK: - Mouse

    func testClicksReachTheControls() throws {
        let values = Values(), window = SettingsWindowProbe.window(Sample(values: values), size: CGSize(width: 600, height: 340))
        defer { SettingsWindowProbe.close(window) }
        SettingsWindowProbe.pause(0.2)
        // Four rows of 59 pt in the middle of 340.
        func row(_ index: Int) -> CGFloat { 170 + 59 * (CGFloat(index) - 1.5) }
        SettingsWindowProbe.click(window, 600 - 20 - 22 - 20, row(1))
        XCTAssertTrue(values.isOn)
        SettingsWindowProbe.click(window, 600 - 20 - 22 - 20, row(3))
        XCTAssertEqual(values.presses, 1)
        let plus = 42 + Cutaway.Typography.sentence.width(of: "Tell me above") + 7 + 30 + Cutaway.Typography.sentence.width(of: "100%") + 15
        SettingsWindowProbe.click(window, plus, row(2))
        XCTAssertEqual(values.limit, 85)
    }

    // MARK: - Values

    func testAStepperStaysOnItsGridAndInItsRange() {
        func next(_ value: Double, _ up: Bool) -> Double { PillStepper.next(after: value, up: up, in: 50...100, step: 5) }
        XCTAssertEqual(next(80, true), 85)
        XCTAssertEqual(next(80, false), 75)
        XCTAssertEqual(next(83, true), 85)
        XCTAssertEqual(next(83, false), 80)
        XCTAssertEqual(next(100, true), 100)
        XCTAssertEqual(next(50, false), 50)
        XCTAssertEqual(PillStepper.next(after: 0.3, up: true, in: 0...1, step: 0.1), 0.4, accuracy: 1e-9)
    }

    func testASentenceBreaksWhereItHasNoRoom() {
        let sizes = [100, 60, 120, 60].map { CGSize(width: $0, height: 22) }
        XCTAssertEqual(SentenceFlow.lines(sizes, width: 400).map(\.items), [[0, 1, 2, 3]])
        XCTAssertEqual(SentenceFlow.lines(sizes, width: 200).map(\.items), [[0, 1], [2, 3]])
        XCTAssertEqual(SentenceFlow.lines(sizes, width: 90).map(\.items), [[0], [1], [2], [3]])
        XCTAssertEqual(SentenceFlow.lines(sizes, width: 200).map(\.height), [34, 34])
        XCTAssertEqual(SentenceFlow.lines([], width: 200), [])
    }

    /// White on a switch or an update button, and coloured words on a pill.
    func testTheirColoursHaveEnoughContrast() {
        for isDark in [false, true] {
            for category in [nil] + MetricCategory.allCases.map(Optional.some) {
                let tint = CutawayPalette.SettingsTint(category, dark: isDark), name = "\(category?.rawValue ?? "blue") \(isDark)"
                XCTAssertGreaterThanOrEqual(tint.text.contrastRatio(with: tint.pill), 4.5, name)
                XCTAssertGreaterThanOrEqual(PaletteContrast.white.contrastRatio(with: tint.fill), 3, name)
            }
            XCTAssertGreaterThanOrEqual(CutawayPalette.destructiveText(dark: isDark).contrastRatio(with: CutawayPalette.destructiveButton(dark: isDark)), 4.5)
        }
        for ground in CutawayPalette.updateCard {
            XCTAssertGreaterThanOrEqual(PaletteContrast.white.contrastRatio(with: CutawayPalette.updateSecondButton.composited(over: ground)), 4.5)
        }
        XCTAssertGreaterThanOrEqual(CutawayPalette.updateButtonText.contrastRatio(with: PaletteContrast.white), 4.5)
    }
}

/// A window for keys, clicks and VoiceOver. It believes it is the active one, so nothing is taken from the user.
@MainActor
enum SettingsWindowProbe {
    final class KeyWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var canBecomeKey: Bool { true }
    }

    struct Element: CustomStringConvertible {
        let object: NSObject
        let name: String
        let value: String
        let role: NSAccessibility.Role
        let subrole: NSAccessibility.Subrole?
        var description: String { "\(role.rawValue) \(name) = \(value)\n" }

        func press() -> Bool { (object as? any NSAccessibilityProtocol)?.accessibilityPerformPress() ?? performs("accessibilityPerformPress") }
        func perform(_ name: String) { _ = performs(name) }
        var actions: [String] {
            let names = NSSelectorFromString("accessibilityActionNames")
            let all = object.responds(to: names) ? object.perform(names)?.takeUnretainedValue() as? [String] ?? [] : []
            return all + ["accessibilityPerformPress", "accessibilityPerformShowMenu"].filter { object.responds(to: NSSelectorFromString($0)) }
        }
        private func performs(_ name: String) -> Bool {
            let selector = NSSelectorFromString(name)
            guard object.responds(to: selector) else { return false }
            _ = object.perform(selector)
            return true
        }
    }

    /// Catches the menu that `open` opens, reads it and chooses an item. It never gets onto the desktop, where it would take over
    /// the run loop and wait for the user. SwiftUI opens it with a private method of AppKit, so this skips where there is none.
    /// From the first use on every menu is caught: one that opens late, on a slow computer, must not wait for a user either.
    /// - Parameter otherwise: Another way to open it, if there is no menu after 2 seconds.
    static func menu(choosing title: String, _ open: () -> Void, otherwise: (() -> Void)? = nil) throws -> (titles: [String], checked: [String]) {
        guard catchesMenus else { throw XCTSkip("This macOS opens menus in another way") }
        var titles = [String](), checked = [String]()
        whenMenuOpens = { menu in
            menu.delegate?.menuNeedsUpdate?(menu)
            let items = menu.items.filter { !$0.isSeparatorItem && !$0.title.isEmpty }
            titles = items.map(\.title)
            checked = items.filter { $0.state == .on }.map(\.title)
            if let index = menu.items.firstIndex(where: { $0.title == title }) { menu.performActionForItem(at: index) }
        }
        defer { whenMenuOpens = nil }
        open()
        for _ in 0..<40 where titles.isEmpty { pause(0.05) }
        if titles.isEmpty { otherwise?() }
        for _ in 0..<160 where titles.isEmpty { pause(0.05) }
        XCTAssertTrue(titles.contains(title), "\(title) is not in the menu: \(titles)")
        pause(0.1)
        return (titles, checked)
    }

    private static var whenMenuOpens: ((NSMenu) -> Void)?

    private static let catchesMenus: Bool = {
        let name = NSSelectorFromString("popUpMenu:atLocation:width:view:selectedItemIndexProvider:font:positioningRect:flags:options:")
        guard let method = NSClassFromString("NSCocoaMenuImpl").flatMap({ class_getInstanceMethod($0, name) }) else { return false }
        // Only the first argument is of interest. The others stay in their registers.
        let caught: @convention(block) (AnyObject, NSMenu) -> Void = { _, menu in whenMenuOpens?(menu) }
        method_setImplementation(method, imp_implementationWithBlock(caught))
        return true
    }()

    static func pause(_ seconds: Double) { PictureCostTests.pause(seconds) }

    static func window<V: View>(_ view: V, size: CGSize) -> NSWindow {
        let window = KeyWindow(
            contentRect: NSRect(origin: CGPoint(x: -9_000, y: -9_000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.orderFrontRegardless()
        return window
    }

    static func close(_ window: NSWindow) {
        window.contentView = nil
        window.close()
    }

    static func press(_ window: NSWindow, _ characters: String, _ code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) else { return }
            window.sendEvent(event)
        }
        pause(0.05)
    }

    /// Counted from the top left, like the boards.
    static func click(_ window: NSWindow, _ x: CGFloat, _ y: CGFloat) {
        XCTAssertNoThrow(try click(window, at: NSPoint(x: x, y: window.frame.height - y)))
        pause(0.1)
    }

    /// In the coordinates of the window. Some controls, such as a text field on macOS 26, wait inside the press for the
    /// release: like that of a real mouse it has to be on its way already, or they wait forever.
    static func click(_ window: NSWindow, at point: NSPoint) throws {
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0))
        }
        let application = NSApplication.shared, release = try event(.leftMouseUp)
        application.postEvent(release, atStart: false)
        window.sendEvent(try event(.leftMouseDown))
        // Nothing waited for it: it still has to be sent.
        if application.nextEvent(matching: .leftMouseUp, until: .distantPast, inMode: .default, dequeue: true) != nil { window.sendEvent(release) }
    }

    /// Everything VoiceOver stops at, in its order.
    static func elements(in window: NSWindow, atLeast count: Int) throws -> [Element] {
        pause(0.3)
        // SwiftUI builds its elements only once something like VoiceOver asks for them, and then a little later.
        NSApplication.shared.finishLaunching()
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(getpid()), "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        let view = try XCTUnwrap(window.contentView)
        func ask(_ element: NSObject, _ name: String) -> Any? {
            let selector = NSSelectorFromString(name)
            return element.responds(to: selector) ? element.perform(selector)?.takeUnretainedValue() : nil
        }
        func read(_ item: Any) -> [Element] {
            guard let object = item as? NSObject else { return [] }
            let children = (ask(object, "accessibilityChildren") as? [Any] ?? []).flatMap(read)
            if !children.isEmpty { return children }
            let title = (ask(object, "accessibilityTitle") as? NSAttributedString)?.string ?? ask(object, "accessibilityTitle") as? String
            let label = ask(object, "accessibilityLabel") as? String
            let value = (ask(object, "accessibilityValueDescription") as? String) ?? ask(object, "accessibilityValue").map { "\($0)" } ?? ""
            let name = [label, title].compactMap { $0 }.first { !$0.isEmpty } ?? ""
            guard !name.isEmpty || !value.isEmpty else { return [] }
            return [Element(
                object: object, name: name, value: value, role: .init(rawValue: ask(object, "accessibilityRole") as? String ?? ""),
                subrole: (ask(object, "accessibilitySubrole") as? String).map(NSAccessibility.Subrole.init(rawValue:)))]
        }
        for _ in 0..<20 where read(view).count < count {
            _ = view.accessibilityHitTest(NSPoint(x: window.frame.minX + 60, y: window.frame.maxY - 60))
            pause(0.1)
        }
        return read(view)
    }
}
