import CoreFoundation
import Foundation
import IOKit

public struct SystemPowerReading: Codable, Sendable {
    public let systemWatts: Double?
    public let inputWatts: Double?
    public let externalConnected: Bool?
    public let sampledAt: Date
    public let unavailableReason: String?
    public let battery: BatteryReading?

    public init(
        systemWatts: Double?, inputWatts: Double? = nil, externalConnected: Bool? = nil,
        sampledAt: Date = Date(), unavailableReason: String? = nil, battery: BatteryReading? = nil
    ) {
        self.systemWatts = systemWatts
        self.inputWatts = inputWatts
        self.externalConnected = externalConnected
        self.sampledAt = sampledAt
        self.unavailableReason = unavailableReason
        self.battery = battery
    }

    public var report: String {
        var sections = [
            "iPorts · 整机功率（系统遥测）",
            "整机负载：\(systemWatts.map { String(format: "%.2f W", $0) } ?? "系统未提供")",
            "外部电源输入：\(inputWatts.map { String(format: "%.2f W", $0) } ?? "系统未提供")",
            "数据来源：AppleSmartBattery / PowerTelemetryData",
            "整机负载来自 SystemLoad；外部输入来自 SystemPowerIn，可能包含电池充电。均非插座实测功率。",
            unavailableReason ?? "固件报告值；刷新频率与精度取决于机型和系统。",
        ]
        if let battery { sections.append(battery.report) }
        return sections.joined(separator: "\n")
    }
}

enum SystemPowerReader {
    static func read() -> SystemPowerReading {
        let sources = BatteryReader.powerSources()
        do {
            let entries = try Registry.entries(matching: "AppleSmartBattery")
            defer { for entry in entries { IOObjectRelease(entry) } }
            var properties: [String: Any] = [:]
            if let entry = entries.first {
                // Read only needed properties; do not poll privileged tools or an SMC user client.
                for key in ["PowerTelemetryData", "ExternalConnected"] + BatteryReader.registryKeys {
                    properties[key] = IORegistryEntryCreateCFProperty(
                        entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
                }
            }
            return parse(
                properties["PowerTelemetryData"] as? [String: Any],
                externalConnected: properties["ExternalConnected"] as? Bool,
                batteryProperties: properties, powerSources: sources)
        } catch {
            return SystemPowerReading(
                systemWatts: nil, unavailableReason: "整机功率读取失败：\(error.localizedDescription)",
                battery: BatteryReader.parse([:], sources: sources))
        }
    }

    static func parse(
        _ telemetry: [String: Any]?, externalConnected: Bool?,
        batteryProperties: [String: Any] = [:], powerSources: [[String: Any]] = []
    ) -> SystemPowerReading {
        let system = watts(telemetry?["SystemLoad"])
        let external =
            externalConnected
            ?? BatteryReader.internalSource(powerSources).flatMap { BatteryReader.externalConnected($0) }
        var properties = batteryProperties
        if let external { properties["ExternalConnected"] = external }
        return SystemPowerReading(
            systemWatts: system,
            inputWatts: external == true ? watts(telemetry?["SystemPowerIn"]) : nil,
            externalConnected: external,
            unavailableReason: system == nil ? "系统未提供有效的整机负载遥测；不以充电器额定功率或电池功率替代。" : nil,
            battery: BatteryReader.parse(properties, sources: powerSources))
    }

    private static func watts(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let milliwatts = number.doubleValue
        // Firmware fields are not a stable API. Reject malformed values, including unsigned error sentinels.
        guard milliwatts.isFinite, milliwatts >= 0, milliwatts <= 10_000_000 else { return nil }
        return milliwatts / 1_000
    }
}
