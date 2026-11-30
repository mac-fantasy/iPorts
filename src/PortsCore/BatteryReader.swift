import CoreFoundation
import Foundation
import IOKit.ps

enum BatteryReader {
    static let registryKeys = [
        "BatteryInstalled", "BatteryData", "CurrentCapacity", "MaxCapacity", "AppleRawMaxCapacity",
        "NominalChargeCapacity", "DesignCapacity", "IsCharging", "FullyCharged", "CycleCount", "Voltage",
        "Amperage",
    ]

    static func powerSources() -> [[String: Any]] {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return [] }
        return list.compactMap { source in
            IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any]
        }
    }

    static func internalSource(_ sources: [[String: Any]]) -> [String: Any]? {
        sources.first {
            $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
                && boolean($0[kIOPSIsPresentKey]) != false
        }
    }

    static func parse(_ properties: [String: Any], sources: [[String: Any]]) -> BatteryReading? {
        let source = internalSource(sources) ?? [:]
        let installed = boolean(properties["BatteryInstalled"])
        // Desktop Macs may publish AppleSmartBattery with all-zero battery fields.
        guard installed != false, installed == true || !source.isEmpty else { return nil }
        let data = properties["BatteryData"] as? [String: Any] ?? [:]
        let external = boolean(properties["ExternalConnected"]) ?? externalConnected(source)
        let charging = boolean(source[kIOPSIsChargingKey]) ?? boolean(properties["IsCharging"])
        let full =
            boolean(source[kIOPSIsChargedKey]) ?? boolean(properties["FullyCharged"])
            ?? integer(data["FullyCharged"], maximum: 1).map { $0 == 1 }
        let current = signedCurrent(properties["Amperage"]) ?? signedCurrent(source[kIOPSCurrentKey])
        let state: BatteryChargeState
        if external == false {
            state = .discharging
        } else if charging == true {
            state = .charging
        } else if let current, current < 0 {
            state = .discharging
        } else if external == true, full == true {
            state = .fullyCharged
        } else if external == true, charging == false {
            state = .notCharging
        } else {
            state = .unknown
        }

        let percentage =
            ratio(source[kIOPSCurrentCapacityKey], source[kIOPSMaxCapacityKey], maximum: 100)
            ?? ratio(properties["CurrentCapacity"], properties["MaxCapacity"], maximum: 100)
            ?? ratio(data["CurrentCapacity"], data["MaxCapacity"], maximum: 100)

        // Never mix the normalized 0...100 MaxCapacity with a capacity in mAh.
        let capacityRange = 101.0...100_000.0
        let fullCapacity =
            number(properties["NominalChargeCapacity"], in: capacityRange)
            ?? number(data["NominalChargeCapacity"], in: capacityRange)
            ?? number(properties["AppleRawMaxCapacity"], in: capacityRange)
            ?? number(data["AppleRawMaxCapacity"], in: capacityRange)
            ?? number(data["FullChargeCapacity"], in: capacityRange)
            ?? number(properties["MaxCapacity"], in: capacityRange)
        let design =
            number(properties["DesignCapacity"], in: capacityRange)
            ?? number(data["DesignCapacity"], in: capacityRange)
        let health = ratio(fullCapacity, design, maximum: 150)
        let voltage =
            (number(properties["Voltage"], in: 1...100_000)
            ?? number(source[kIOPSVoltageKey], in: 1...100_000)).map { $0 / 1_000 }
        return BatteryReading(
            percentage: percentage, healthPercentage: health, healthCondition: healthCondition(source),
            chargeState: state, cycleCount: integer(properties["CycleCount"], maximum: 100_000),
            fullChargeCapacityMAh: fullCapacity, designCapacityMAh: design, voltage: voltage,
            currentMA: current,
            temperatureCelsius: number(source[kIOPSTemperatureKey], in: -20...100),
            minutesToFull: state == .charging ? minutes(source[kIOPSTimeToFullChargeKey]) : nil,
            minutesToEmpty: state == .discharging && external == false
                ? minutes(source[kIOPSTimeToEmptyKey]) : nil)
    }

    static func externalConnected(_ source: [String: Any]) -> Bool? {
        switch source[kIOPSPowerSourceStateKey] as? String {
        case kIOPSACPowerValue: true
        case kIOPSBatteryPowerValue: false
        default: nil
        }
    }

    private static func healthCondition(_ source: [String: Any]) -> String? {
        if let condition = source[kIOPSBatteryHealthConditionKey] as? String, !condition.isEmpty {
            switch condition {
            case kIOPSCheckBatteryValue: return "建议检修"
            case kIOPSPermanentFailureValue: return "需要更换"
            default: return condition
            }
        }
        switch source[kIOPSBatteryHealthKey] as? String {
        case kIOPSGoodValue: return "正常"
        case kIOPSFairValue: return "容量下降"
        case kIOPSPoorValue: return "需要检修"
        default: return nil
        }
    }

    private static func minutes(_ value: Any?) -> Int? {
        guard let value = integer(value, maximum: 65_534), value > 0 else { return nil }
        return value
    }

    private static func ratio(_ numerator: Any?, _ denominator: Any?, maximum: Double) -> Double? {
        guard let top = number(numerator, in: 0...100_000),
            let bottom = number(denominator, in: 1...100_000)
        else { return nil }
        let result = top / bottom * 100
        return result <= maximum ? result : nil
    }

    private static func number(_ value: Any?, in range: ClosedRange<Double>) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let value = number.doubleValue
        return value.isFinite && range.contains(value) ? value : nil
    }

    private static func integer(_ value: Any?, maximum: Double) -> Int? {
        guard let value = number(value, in: 0...maximum), value.rounded() == value else { return nil }
        return Int(value)
    }

    private static func boolean(_ value: Any?) -> Bool? {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
        return number.boolValue
    }

    private static func signedCurrent(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        // IORegistry can bridge signed amperage as unsigned 32-bit or 64-bit numbers.
        let current: Double
        if number.doubleValue > Double(Int64.max) {
            current = Double(Int64(bitPattern: number.uint64Value))
        } else if (Double(UInt32.max) - 30_000...Double(UInt32.max)).contains(number.doubleValue) {
            current = Double(Int32(bitPattern: number.uint32Value))
        } else {
            current = number.doubleValue
        }
        return current.isFinite && (-30_000...30_000).contains(current) ? current : nil
    }
}
