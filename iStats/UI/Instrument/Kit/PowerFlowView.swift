import SwiftUI
import iStatsCore

/// 3-Node animated power flow diagram (Adapter · Mac · Battery) driven by PowerFlowMath (ADR 0009 / Task 8.5.8h).
/// Dash flow velocity scales calmly with real wattage (< 8 W gentle drift, > 45 W brisk flow without strobe).
public struct PowerFlowView: View {
    public let flow: PowerFlow
    public let variant: PowerStateVariant

    @Environment(\.motionPolicy) private var motionPolicy

    fileprivate static let nodeWidth: CGFloat = 64
    fileprivate static let nodeCenterY: CGFloat = 40
    fileprivate static let macDiameter: CGFloat = 42
    fileprivate static let sideDiameter: CGFloat = 34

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
    /// - `> 45 W`: brisk flow (`28...38 pt/s`, capped to avoid visual strobe)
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

    /// The three ways power can go, each drawn from start to end.
    private struct Tracks {
        var adapterToMac = Path()
        var batteryToMac = Path()
        var adapterToBattery = Path()

        init(width: CGFloat) {
            let row = nodeCenterY
            let adapter = nodeWidth / 2, mac = width / 2, battery = width - nodeWidth / 2
            let gap: CGFloat = 5
            let side = sideDiameter / 2 + gap
            let center = macDiameter / 2 + gap

            adapterToMac.move(to: CGPoint(x: adapter + side, y: row))
            adapterToMac.addLine(to: CGPoint(x: mac - center, y: row))

            batteryToMac.move(to: CGPoint(x: battery - side, y: row))
            batteryToMac.addLine(to: CGPoint(x: mac + center, y: row))

            // Charging passes the Mac by, over the top.
            adapterToBattery.move(to: CGPoint(x: adapter + 8, y: row - side))
            adapterToBattery.addCurve(
                to: CGPoint(x: battery - 8, y: row - side),
                control1: CGPoint(x: adapter + 50, y: -6),
                control2: CGPoint(x: battery - 50, y: -6)
            )
        }
    }

    public var body: some View {
        GeometryReader { proxy in
            let tracks = Tracks(width: proxy.size.width)
            ZStack {
                track(tracks.adapterToMac, watts: flow.adapterToMac)
                track(tracks.batteryToMac, watts: flow.batteryToMac)
                track(tracks.adapterToBattery, watts: flow.adapterToBattery)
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

    // MARK: - Tracks

    @ViewBuilder
    private func track(_ path: Path, watts: Double?) -> some View {
        path.stroke(inactiveColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))
        if let watts, watts > 0 {
            let moves = motionPolicy == .full
            path.stroke(activeColor.opacity(moves ? 0.25 : 0.80), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            if moves {
                MovingDashes(path: path, color: activeColor, lineWidth: 2.2, velocity: Self.dashVelocity(watts: watts))
            }
        }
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
