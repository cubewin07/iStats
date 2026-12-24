import SwiftUI
import iStatsCore

/// Cadence gate for `LiveNumber` (Task 8.5.7 / A12).
/// - Integer formatted strings update on every sample (preserving smooth `.numericText` rolling).
/// - Unit changes commit immediately so scaled values never desync from their unit label.
/// - Fractional formatted strings (containing `.`) enforce a `2.0 s` minimum cadence gate unless
///   `abs(newValue - displayedValue) >= 1.0`.
public struct LiveNumberCadenceGate: Equatable, Sendable {
    public private(set) var displayedValue: Double
    public private(set) var displayedUnit: String?
    public private(set) var lastCommittedAt: TimeInterval
    public let minimumInterval: TimeInterval
    public let bypassDelta: Double

    public init(
        initialValue: Double,
        initialUnit: String? = nil,
        now: TimeInterval = 0,
        minimumInterval: TimeInterval = 2.0,
        bypassDelta: Double = 1.0
    ) {
        self.displayedValue = initialValue
        self.displayedUnit = initialUnit
        self.lastCommittedAt = now
        self.minimumInterval = minimumInterval
        self.bypassDelta = bypassDelta
    }

    /// Evaluates whether `newValue` (with `unit`) at `now` should update `displayedValue`.
    /// - Returns: `true` if `displayedValue` was updated; `false` if gated.
    @discardableResult
    public mutating func evaluate(
        newValue: Double,
        unit: String? = nil,
        formatted: String,
        now: TimeInterval
    ) -> Bool {
        if unit != displayedUnit || !formatted.contains(".") {
            displayedValue = newValue
            displayedUnit = unit
            lastCommittedAt = now
            return true
        }

        let delta = abs(newValue - displayedValue)
        let elapsed = now - lastCommittedAt
        if delta >= bypassDelta || elapsed >= minimumInterval {
            displayedValue = newValue
            displayedUnit = unit
            lastCommittedAt = now
            return true
        }
        return false
    }
}

/// An instrument-grade numeral with tabular digits and baseline unit alignment.
public struct LiveNumber: View {
    public let value: Double
    public let format: (Double) -> String
    public let font: Font
    public let unit: String?
    public let unitFont: Font
    public let bypassCadenceGate: Bool

    @State private var gate: LiveNumberCadenceGate
    @State private var pendingFlushItem: DispatchWorkItem?

    public init(
        value: Double,
        format: @escaping (Double) -> String = { String(format: "%.0f", $0) },
        font: Font = Instrument.Typography.display,
        unit: String? = nil,
        unitFont: Font = Instrument.Typography.unit,
        bypassCadenceGate: Bool = false
    ) {
        self.value = value
        self.format = format
        self.font = font
        self.unit = unit
        self.unitFont = unitFont
        self.bypassCadenceGate = bypassCadenceGate
        self._gate = State(initialValue: LiveNumberCadenceGate(
            initialValue: value,
            initialUnit: unit,
            now: ProcessInfo.processInfo.systemUptime
        ))
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: isHero && unit?.first?.isLetter == true ? 5 : Instrument.Space.xxs) {
            numberView
                .padding(.leading, font == Instrument.Typography.display ? Instrument.opticalInset(
                    for: format(bypassCadenceGate ? value : gate.displayedValue), size: 44
                ) : 0)
            if let shownUnit = (bypassCadenceGate ? unit : gate.displayedUnit) ?? unit {
                Text(shownUnit)
                    .font(unitFont)
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .ignore)
        .accessibilityValue(accessibilityText)
        .onChange(of: value) { newValue in
            handleValueChange(newValue, newUnit: unit)
        }
        .onChange(of: unit) { newUnit in
            handleValueChange(value, newUnit: newUnit)
        }
        .onDisappear {
            pendingFlushItem?.cancel()
            pendingFlushItem = nil
        }
    }

    private func handleValueChange(_ newValue: Double, newUnit: String?) {
        pendingFlushItem?.cancel()
        pendingFlushItem = nil

        let now = ProcessInfo.processInfo.systemUptime
        let formatted = format(newValue)
        if bypassCadenceGate {
            _ = gate.evaluate(newValue: newValue, unit: newUnit, formatted: "0", now: now)
            return
        }
        if gate.evaluate(newValue: newValue, unit: newUnit, formatted: formatted, now: now) {
            return
        }

        let delay = max(0.01, gate.minimumInterval - (now - gate.lastCommittedAt))
        let stateGate = _gate
        let work = DispatchWorkItem {
            let flushNow = ProcessInfo.processInfo.systemUptime
            stateGate.wrappedValue.evaluate(
                newValue: newValue,
                unit: newUnit,
                formatted: formatted,
                now: flushNow
            )
        }
        pendingFlushItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// The digits change at once. Rolling them makes SwiftUI draw the whole panel at the display's rate for most
    /// of every second, which took 10 to 29% of a core (issue #27).
    private var numberView: some View {
        Text(format(bypassCadenceGate ? value : gate.displayedValue))
            .font(font)
            .tracking(opticalTracking)
    }

    private var isHero: Bool {
        font == Instrument.Typography.display || font == Instrument.Typography.displayCompact
    }

    private var opticalTracking: CGFloat {
        if font == Instrument.Typography.display {
            return -1.2
        } else if font == Instrument.Typography.displayCompact {
            return -0.6
        } else {
            return 0.0
        }
    }

    private var accessibilityText: String {
        let shownValue = bypassCadenceGate ? value : gate.displayedValue
        let formatted = format(shownValue)
        if let u = (bypassCadenceGate ? unit : gate.displayedUnit) ?? unit {
            return "\(formatted) \(u)"
        }
        return formatted
    }
}

// MARK: - Previews

#Preview("LiveNumber") {
    LiveNumber(value: 84.0, format: { "\(Int($0))" }, unit: "%")
        .padding()
}
