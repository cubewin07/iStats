import Foundation

/// What a connected charger can give, what arrives, and where it goes.
///
/// Every value is optional: chargers and Macs differ, and the source is not documented.
/// Serial numbers sit in the same dictionaries. Only the keys named here are ever looked at.
public struct ChargerReading: Sendable, Equatable, Codable {
    /// One voltage the charger offers and the most current it gives there.
    public struct Offer: Sendable, Equatable, Codable {
        public let volts: Double
        public let amps: Double

        public init(volts: Double, amps: Double) {
            self.volts = volts
            self.amps = amps
        }
    }

    /// The most the charger can give.
    public let sizeWatts: Double?
    public let name: String?
    public let isWireless: Bool?
    public let agreedVolts: Double?
    public let agreedAmps: Double?
    /// Every voltage it offers, including the agreed one, lowest first.
    public let offers: [Offer]?
    public let arrivingWatts: Double?
    public let arrivingVolts: Double?
    public let arrivingAmps: Double?
    /// What the Mac itself uses.
    public let macWatts: Double?
    /// Positive into the battery, negative out of it.
    public let batteryWatts: Double?

    public init(
        sizeWatts: Double? = nil, name: String? = nil, isWireless: Bool? = nil,
        agreedVolts: Double? = nil, agreedAmps: Double? = nil, offers: [Offer]? = nil,
        arrivingWatts: Double? = nil, arrivingVolts: Double? = nil, arrivingAmps: Double? = nil,
        macWatts: Double? = nil, batteryWatts: Double? = nil
    ) {
        self.sizeWatts = sizeWatts
        self.name = name
        self.isWireless = isWireless
        self.agreedVolts = agreedVolts
        self.agreedAmps = agreedAmps
        self.offers = offers
        self.arrivingWatts = arrivingWatts
        self.arrivingVolts = arrivingVolts
        self.arrivingAmps = arrivingAmps
        self.macWatts = macWatts
        self.batteryWatts = batteryWatts
    }

    /// Reads the properties of `AppleSmartBattery`. Nil when no charger is connected.
    public init?(smartBattery properties: [String: Any]) {
        let adapter = properties["AdapterDetails"] as? [String: Any] ?? [:]
        let isConnected = Self.bool(properties["ExternalConnected"])
            ?? Self.bool(properties["AppleRawExternalConnected"])
            ?? (adapter["Watts"] != nil)
        guard isConnected else { return nil }

        let telemetry = properties["PowerTelemetryData"] as? [String: Any] ?? [:]
        let milliamps = Self.number(properties["InstantAmperage"]) ?? Self.number(properties["Amperage"])
        let millivolts = Self.number(properties["AppleRawBatteryVoltage"]) ?? Self.number(properties["Voltage"])
        let arriving = Self.thousandths(telemetry["SystemPowerIn"])
        // A Mac that is on always uses something, so zero means "not reported".
        let mac = Self.thousandths(telemetry["SystemLoad"], allowsZero: false)

        self.init(
            adapter: adapter,
            arrivingWatts: arriving,
            arrivingVolts: Self.thousandths(telemetry["SystemVoltageIn"], allowsZero: false),
            arrivingAmps: Self.thousandths(telemetry["SystemCurrentIn"]),
            macWatts: mac,
            batteryWatts: Self.batteryWatts(
                reportedMilliwatts: Self.number(telemetry["BatteryPower"]),
                milliamps: milliamps, millivolts: millivolts, arriving: arriving, mac: mac
            )
        )
    }

    /// Reads only the charger's own description, as `IOPSCopyExternalPowerAdapterDetails` also gives it.
    public init(
        adapter: [String: Any],
        arrivingWatts: Double? = nil, arrivingVolts: Double? = nil, arrivingAmps: Double? = nil,
        macWatts: Double? = nil, batteryWatts: Double? = nil
    ) {
        let offers = (adapter["UsbHvcMenu"] as? [[String: Any]])?.compactMap { entry -> Offer? in
            guard let volts = Self.thousandths(entry["MaxVoltage"], allowsZero: false),
                  let amps = Self.thousandths(entry["MaxCurrent"], allowsZero: false) else { return nil }
            return Offer(volts: volts, amps: amps)
        }.sorted { $0.volts < $1.volts }

        self.init(
            sizeWatts: Self.number(adapter["Watts"]).flatMap { $0 > 0 ? $0 : nil },
            name: Self.name(in: adapter),
            isWireless: Self.bool(adapter["IsWireless"]),
            agreedVolts: Self.thousandths(adapter["AdapterVoltage"], allowsZero: false),
            agreedAmps: Self.thousandths(adapter["Current"], allowsZero: false),
            offers: offers.flatMap { $0.isEmpty ? nil : $0 },
            arrivingWatts: arrivingWatts, arrivingVolts: arrivingVolts, arrivingAmps: arrivingAmps,
            macWatts: macWatts, batteryWatts: batteryWatts
        )
    }

    /// "65W USB-C Power Adapter", or "65 W charger" when it gave no name.
    public var label: String {
        if let name { return name }
        guard let sizeWatts else { return "Charger" }
        return "\(Int(sizeWatts.rounded())) W charger"
    }

    /// The values this charger or Mac did not report, for the log. Names only, never a value.
    public var missingValues: [String] {
        let values: [(String, Bool)] = [
            ("size", sizeWatts == nil), ("name", name == nil), ("wireless", isWireless == nil),
            ("agreed volts", agreedVolts == nil), ("agreed amps", agreedAmps == nil), ("voltages", offers == nil),
            ("arriving watts", arrivingWatts == nil), ("arriving volts", arrivingVolts == nil),
            ("arriving amps", arrivingAmps == nil), ("Mac watts", macWatts == nil), ("battery watts", batteryWatts == nil)
        ]
        return values.filter(\.1).map(\.0)
    }

    // MARK: - Reading the dictionary

    private static func name(in adapter: [String: Any]) -> String? {
        func text(_ key: String) -> String? {
            let text = (adapter[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.flatMap { $0.isEmpty ? nil : $0 }
        }
        if let name = text("Name") { return name }
        // Without a name, macOS often describes only the kind, in lower case: "pd charger", "usb host".
        guard let description = text("Description"), description != description.lowercased() else { return nil }
        return description
    }

    /// The direction of `BatteryPower` is not documented, so it is taken from the battery's current,
    /// which is positive while charging, or else from whether the Mac uses more than arrives.
    private static func batteryWatts(
        reportedMilliwatts: Double?, milliamps: Double?, millivolts: Double?, arriving: Double?, mac: Double?
    ) -> Double? {
        if let reportedMilliwatts {
            let watts = abs(reportedMilliwatts) / 1_000
            if watts == 0 { return 0 }
            if let milliamps, milliamps != 0 { return milliamps > 0 ? watts : -watts }
            if let arriving, let mac, arriving != mac { return arriving > mac ? watts : -watts }
            // Without a direction the number could mean the opposite.
            return nil
        }
        guard let milliamps, let millivolts, millivolts > 0 else { return nil }
        return milliamps * millivolts / 1_000_000
    }

    /// Signed, because the registry prints a negative current as a huge unsigned number.
    private static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber else { return nil }
        return CFNumberIsFloatType(number) ? number.doubleValue : Double(number.int64Value)
    }

    private static func thousandths(_ value: Any?, allowsZero: Bool = true) -> Double? {
        guard let number = number(value), number > 0 || (allowsZero && number == 0) else { return nil }
        return number / 1_000
    }

    private static func bool(_ value: Any?) -> Bool? {
        (value as? NSNumber)?.boolValue
    }
}
