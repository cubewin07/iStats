import SwiftUI
import iStatsCore

/// 3-Node animated power flow diagram (Adapter · Mac · Battery) driven by PowerFlowMath (ADR 0009 / Task 8.5.8h).
/// Dash flow velocity scales calmly with real wattage (< 8 W gentle drift, > 45 W brisk flow without strobe).
public struct PowerFlowView: View {
    public let flow: PowerFlow
    public let variant: PowerStateVariant

    @Environment(\.motionPolicy) private var motionPolicy
    @State private var animationOrigin: TimeInterval = Date().timeIntervalSinceReferenceDate

    private static let dashPattern: [CGFloat] = [5.0, 7.0]
    private static let dashPeriod: Double = 12.0
    private static let nodeWidth: CGFloat = 64
    private static let nodeCenterY: CGFloat = 40
    private static let macDiameter: CGFloat = 42
    private static let sideDiameter: CGFloat = 34

    public init(flow: PowerFlow, variant: PowerStateVariant) {
        self.flow = flow
        self.variant = variant
    }

    private var activeColor: Color {
        if variant == .powerDeficit {
            return CategoryPalette.statusColor(for: .warning)
        } else if variant == .onHold {
            return CategoryPalette.statusColor(for: .elevated)
        } else {
            return CategoryPalette.color(for: .power)
        }
    }

    private var inactiveColor: Color {
        Color.secondary.opacity(0.14)
    }

    /// Maps real wattage to a calm, strobe-free dash velocity in points per second.
    /// - `< 8 W`: gentle drift (`4...10 pt/s`)
    /// - `8...45 W`: steady ramp (`10...28 pt/s`)
    /// - `> 45 W`: brisk flow (`28...38 pt/s`, capped to avoid visual strobe at 30 Hz)
    internal static func dashVelocity(watts: Double) -> Double {
        guard watts > 0, watts.isFinite else { return 0.0 }
        if watts < 8.0 {
            return 4.0 + (watts / 8.0) * 6.0
        } else if watts <= 45.0 {
            let t = (watts - 8.0) / (45.0 - 8.0)
            return 10.0 + t * 18.0
        } else {
            let extra = min(1.0, (watts - 45.0) / 55.0)
            return 28.0 + extra * 10.0
        }
    }

    public var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: motionPolicy != .full)) { timeline in
            let elapsed = max(0.0, timeline.date.timeIntervalSinceReferenceDate - animationOrigin)

            Canvas { context, size in
                let row = Self.nodeCenterY
                let adapter = CGPoint(x: Self.nodeWidth / 2, y: row)
                let mac = CGPoint(x: size.width / 2, y: row)
                let battery = CGPoint(x: size.width - Self.nodeWidth / 2, y: row)
                let gap: CGFloat = 5
                let side = Self.sideDiameter / 2 + gap
                let center = Self.macDiameter / 2 + gap

                // Power always moves along these paths from start to end.
                var pathAdapterToMac = Path()
                pathAdapterToMac.move(to: CGPoint(x: adapter.x + side, y: row))
                pathAdapterToMac.addLine(to: CGPoint(x: mac.x - center, y: row))

                var pathBatteryToMac = Path()
                pathBatteryToMac.move(to: CGPoint(x: battery.x - side, y: row))
                pathBatteryToMac.addLine(to: CGPoint(x: mac.x + center, y: row))

                // Charging passes the Mac by, over the top.
                var pathAdapterToBattery = Path()
                pathAdapterToBattery.move(to: CGPoint(x: adapter.x + 8, y: row - side))
                pathAdapterToBattery.addCurve(
                    to: CGPoint(x: battery.x - 8, y: row - side),
                    control1: CGPoint(x: adapter.x + 50, y: -6),
                    control2: CGPoint(x: battery.x - 50, y: -6)
                )

                // Draw baseline tracks
                let trackStroke = StrokeStyle(lineWidth: 2, lineCap: .round)
                context.stroke(pathAdapterToMac, with: .color(inactiveColor), style: trackStroke)
                context.stroke(pathBatteryToMac, with: .color(inactiveColor), style: trackStroke)
                context.stroke(pathAdapterToBattery, with: .color(inactiveColor), style: trackStroke)

                // Edge 1: Adapter -> Mac
                if let w = flow.adapterToMac, w > 0 {
                    drawActiveFlow(
                        in: &context,
                        path: pathAdapterToMac,
                        watts: w,
                        elapsed: elapsed,
                        color: activeColor
                    )
                }

                // Edge 2: Battery -> Mac
                if let w = flow.batteryToMac, w > 0 {
                    let col = (variant == .powerDeficit)
                        ? CategoryPalette.statusColor(for: .warning)
                        : activeColor
                    drawActiveFlow(
                        in: &context,
                        path: pathBatteryToMac,
                        watts: w,
                        elapsed: elapsed,
                        color: col
                    )
                }

                // Edge 3: Adapter -> Battery
                if let w = flow.adapterToBattery, w > 0 {
                    drawActiveFlow(
                        in: &context,
                        path: pathAdapterToBattery,
                        watts: w,
                        elapsed: elapsed,
                        color: activeColor
                    )
                }
            }
            .frame(height: 92)
            .overlay(
                HStack(alignment: .top, spacing: 0) {
                    // Node 1: Adapter
                    let adapterW = (flow.adapterToMac ?? 0) + (flow.adapterToBattery ?? 0)
                    powerNode(
                        icon: "powerplug.fill",
                        label: "Adapter",
                        watts: adapterW > 0 ? adapterW : nil,
                        isActive: adapterW > 0
                    )

                    Spacer()

                    // Node 2: Mac
                    let macW = (flow.adapterToMac ?? 0) + (flow.batteryToMac ?? 0)
                    powerNode(
                        icon: "laptopcomputer",
                        label: "Mac",
                        diameter: Self.macDiameter,
                        watts: macW > 0 ? macW : nil,
                        isActive: macW > 0
                    )

                    Spacer()

                    // Node 3: Battery
                    let battW = flow.adapterToBattery ?? flow.batteryToMac
                    powerNode(
                        icon: "battery.100percent",
                        label: "Battery",
                        watts: battW,
                        wattsPrefix: flow.adapterToBattery != nil ? "+" : (flow.batteryToMac != nil ? "\u{2212}" : nil),
                        isActive: battW != nil && battW! > 0
                    )
                }
                .padding(.top, Self.nodeCenterY - Self.macDiameter / 2),
                alignment: .top
            )
        }
    }

    // MARK: - Active Flow Renderer

    private func drawActiveFlow(
        in context: inout GraphicsContext,
        path: Path,
        watts: Double,
        elapsed: TimeInterval,
        color: Color
    ) {
        let baseOpacity = (motionPolicy == .full) ? 0.25 : 0.80
        context.stroke(
            path,
            with: .color(color.opacity(baseOpacity)),
            style: StrokeStyle(lineWidth: 2.0, lineCap: .round)
        )

        guard motionPolicy == .full else { return }

        let velocity = Self.dashVelocity(watts: watts)
        guard velocity > 0 else { return }

        let distance = (elapsed * velocity).truncatingRemainder(dividingBy: Self.dashPeriod)
        let dashStyle = StrokeStyle(
            lineWidth: 2.2,
            lineCap: .round,
            dash: Self.dashPattern,
            dashPhase: -CGFloat(distance)
        )
        context.stroke(path, with: .color(color), style: dashStyle)
    }

    // MARK: - Node Component

    @ViewBuilder
    private func powerNode(
        icon: String,
        label: String,
        diameter: CGFloat = PowerFlowView.sideDiameter,
        watts: Double?,
        wattsPrefix: String? = nil,
        isActive: Bool
    ) -> some View {
        VStack(spacing: Instrument.Space.xxs) {
            ZStack {
                Circle()
                    .fill(isActive ? activeColor.opacity(0.14) : Color.primary.opacity(0.05))
                Circle()
                    .strokeBorder(isActive ? activeColor : inactiveColor, lineWidth: 1.5)

                Image(systemName: icon)
                    .font(Instrument.Typography.icon(diameter > Self.sideDiameter ? 17 : Instrument.Icon.medium, weight: .semibold))
                    .foregroundColor(isActive ? activeColor : .secondary)
            }
            .frame(width: diameter, height: diameter)
            // Every label starts on the same line, whatever the size of its circle.
            .frame(height: Self.macDiameter)

            Text(label)
                .font(Instrument.Typography.micro)
                .foregroundColor(.secondary)

            if let w = watts, w > 0 {
                let prefix = wattsPrefix ?? ""
                Text("\(prefix)\(String(format: "%.1f", w)) W")
                    .font(Instrument.Typography.value)
                    .foregroundColor(isActive ? .primary : .secondary)
            } else {
                Text("—")
                    .font(Instrument.Typography.value)
                    .foregroundColor(.secondary.opacity(0.5))
            }
        }
        .frame(width: Self.nodeWidth)
    }
}

#if DEBUG
struct PowerFlowView_Previews: PreviewProvider {
    static var previews: some View {
        VStack(spacing: Instrument.Space.xxxl) {
            // Gentle low-draw charging
            PowerFlowView(
                flow: PowerFlow(adapterToMac: 5.2, adapterToBattery: 18.0, batteryToMac: nil, batteryNetWatts: 18.0),
                variant: .charging
            )
            // Discharging
            PowerFlowView(
                flow: PowerFlow(adapterToMac: nil, adapterToBattery: nil, batteryToMac: 22.0, batteryNetWatts: -22.0),
                variant: .discharging
            )
            // High-draw Power Deficit
            PowerFlowView(
                flow: PowerFlow(adapterToMac: 30.0, adapterToBattery: nil, batteryToMac: 52.0, batteryNetWatts: -52.0),
                variant: .powerDeficit
            )
        }
        .padding()
        .background(Color.black)
    }
}
#endif
