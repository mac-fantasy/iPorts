import Foundation

public enum BatteryChargeState: String, Codable, Sendable {
    case charging, discharging, fullyCharged, notCharging, unknown

    public var title: String {
        switch self {
        case .charging: "正在充电"
        case .discharging: "正在放电"
        case .fullyCharged: "已充满"
        case .notCharging: "已接电，未充电"
        case .unknown: "充电状态未提供"
        }
    }
}

public struct BatteryReading: Codable, Sendable {
    public let percentage: Double?
    public let healthPercentage: Double?
    public let healthCondition: String?
    public let chargeState: BatteryChargeState
    public let cycleCount: Int?
    public let fullChargeCapacityMAh: Double?
    public let designCapacityMAh: Double?
    public let voltage: Double?
    public let currentMA: Double?
    public let temperatureCelsius: Double?
    public let minutesToFull: Int?
    public let minutesToEmpty: Int?

    public init(
        percentage: Double? = nil, healthPercentage: Double? = nil, healthCondition: String? = nil,
        chargeState: BatteryChargeState = .unknown, cycleCount: Int? = nil,
        fullChargeCapacityMAh: Double? = nil, designCapacityMAh: Double? = nil,
        voltage: Double? = nil, currentMA: Double? = nil, temperatureCelsius: Double? = nil,
        minutesToFull: Int? = nil, minutesToEmpty: Int? = nil
    ) {
        self.percentage = percentage
        self.healthPercentage = healthPercentage
        self.healthCondition = healthCondition
        self.chargeState = chargeState
        self.cycleCount = cycleCount
        self.fullChargeCapacityMAh = fullChargeCapacityMAh
        self.designCapacityMAh = designCapacityMAh
        self.voltage = voltage
        self.currentMA = currentMA
        self.temperatureCelsius = temperatureCelsius
        self.minutesToFull = minutesToFull
        self.minutesToEmpty = minutesToEmpty
    }

    /// Positive values charge the battery; negative values discharge it. Do not
    /// attribute power when the current's direction contradicts the reported state.
    public var watts: Double? {
        guard let voltage, let currentMA else { return nil }
        if currentMA == 0 { return 0 }
        switch chargeState {
        case .charging where currentMA > 0, .discharging where currentMA < 0:
            return voltage * currentMA / 1_000
        default:
            return nil
        }
    }

    public var symbol: String {
        if chargeState == .charging { return "battery.100percent.bolt" }
        guard let percentage else { return "battery.0percent" }
        if percentage >= 90 { return "battery.100percent" }
        if percentage >= 60 { return "battery.75percent" }
        if percentage >= 35 { return "battery.50percent" }
        if percentage >= 10 { return "battery.25percent" }
        return "battery.0percent"
    }

    public var report: String {
        [
            "内置电池",
            "电池数据来源：IOPowerSources / AppleSmartBattery",
            "当前电量：\(percentage.map { String(format: "%.0f%%", $0) } ?? "系统未提供")",
            "充电状态：\(chargeState.title)",
            "容量健康度（估算）：\(healthPercentage.map { String(format: "%.1f%%", $0) } ?? "系统未提供")",
            "健康状态：\(healthCondition ?? "系统未提供")",
            "循环次数：\(cycleCount.map(String.init) ?? "系统未提供")",
            "满充容量：\(fullChargeCapacityMAh.map { String(format: "%.0f mAh", $0) } ?? "系统未提供")",
            "设计容量：\(designCapacityMAh.map { String(format: "%.0f mAh", $0) } ?? "系统未提供")",
            "电压：\(voltage.map { String(format: "%.2f V", $0) } ?? "系统未提供")",
            "电流：\(currentMA.map { String(format: "%.0f mA", $0) } ?? "系统未提供")",
            "温度：\(temperatureCelsius.map { String(format: "%.1f °C", $0) } ?? "系统未提供")",
            "电池功率（电压 × 电流）：\(watts.map { String(format: "%+.2f W", $0) } ?? "系统未提供")",
            "预计充满：\(minutesToFull.map { "\($0) 分钟" } ?? "系统未提供 / 不适用")",
            "预计续航：\(minutesToEmpty.map { "\($0) 分钟" } ?? "系统未提供 / 不适用")",
            "健康度按满充容量 ÷ 设计容量计算，可能与系统设置不同。电池功率正值表示充电，负值表示放电，不替代整机负载。",
        ].joined(separator: "\n")
    }
}
