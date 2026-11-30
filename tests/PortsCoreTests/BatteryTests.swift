import Foundation
import IOKit.ps
import XCTest

@testable import PortsCore

final class BatteryTests: XCTestCase {
    private var source: [String: Any] {
        [
            kIOPSTypeKey: kIOPSInternalBatteryType, kIOPSIsPresentKey: true,
            kIOPSPowerSourceStateKey: kIOPSACPowerValue, kIOPSIsChargingKey: true,
            kIOPSCurrentCapacityKey: 75, kIOPSMaxCapacityKey: 100,
            kIOPSBatteryHealthKey: kIOPSGoodValue, kIOPSTimeToFullChargeKey: 45,
        ]
    }

    private var properties: [String: Any] {
        [
            "BatteryInstalled": true, "ExternalConnected": true, "IsCharging": true,
            "CurrentCapacity": 70, "MaxCapacity": 100, "NominalChargeCapacity": 4_800,
            "AppleRawMaxCapacity": 4_750, "DesignCapacity": 6_000, "CycleCount": 237,
            "Voltage": 12_000, "Amperage": 1_000,
        ]
    }

    func testChargingBatterySeparatesPercentageFromCapacityHealth() throws {
        let battery = try XCTUnwrap(BatteryReader.parse(properties, sources: [source]))
        XCTAssertEqual(battery.percentage, 75)
        XCTAssertEqual(battery.healthPercentage, 80)
        XCTAssertEqual(battery.fullChargeCapacityMAh, 4_800)
        XCTAssertEqual(battery.healthCondition, "正常")
        XCTAssertEqual(battery.chargeState, .charging)
        XCTAssertEqual(battery.cycleCount, 237)
        XCTAssertEqual(battery.voltage, 12)
        XCTAssertEqual(battery.watts, 12)
        XCTAssertEqual(battery.minutesToFull, 45)
        XCTAssertNil(battery.minutesToEmpty)
        XCTAssertTrue(battery.report.contains("容量健康度（估算）：80.0%"))
    }

    func testDesktopTelemetryAndExternalPowerSourcesAreNotInternalBatteries() {
        XCTAssertNil(
            BatteryReader.parse(
                [
                    "BatteryInstalled": false, "CurrentCapacity": 0, "MaxCapacity": 0, "CycleCount": 0,
                ], sources: []))
        XCTAssertNil(
            BatteryReader.parse([:], sources: [[kIOPSTypeKey: kIOPSUPSType, kIOPSIsPresentKey: true]]))
        XCTAssertNil(BatteryReader.parse(["MaxCapacity": 100, "CurrentCapacity": 50], sources: []))
        var absent = source
        absent[kIOPSIsPresentKey] = false
        XCTAssertNil(BatteryReader.parse([:], sources: [absent]))
    }

    func testPublicPowerSourceWorksWithoutSmartBatteryRegistry() throws {
        var source = source
        source[kIOPSPowerSourceStateKey] = kIOPSBatteryPowerValue
        source[kIOPSIsChargingKey] = false
        source[kIOPSTimeToEmptyKey] = 95
        source[kIOPSVoltageKey] = 12_000
        source[kIOPSCurrentKey] = -500
        source[kIOPSTemperatureKey] = 32
        let reading = SystemPowerReader.parse(nil, externalConnected: nil, powerSources: [source])
        let battery = try XCTUnwrap(reading.battery)
        XCTAssertNil(reading.systemWatts)
        XCTAssertEqual(reading.externalConnected, false)
        XCTAssertEqual(battery.chargeState, .discharging)
        XCTAssertEqual(battery.percentage, 75)
        XCTAssertEqual(battery.minutesToEmpty, 95)
        XCTAssertNil(battery.minutesToFull)
        XCTAssertEqual(battery.watts, -6)
        XCTAssertEqual(battery.temperatureCelsius, 32)
        XCTAssertNil(battery.healthPercentage)
    }

    func testNestedBatteryDataSupportsCapacityAndFullChargeFlag() throws {
        let battery = try XCTUnwrap(
            BatteryReader.parse(
                [
                    "BatteryInstalled": true, "ExternalConnected": true, "IsCharging": false,
                    "BatteryData": [
                        "CurrentCapacity": 100, "MaxCapacity": 100, "FullyCharged": 1,
                        "NominalChargeCapacity": 5_000, "FullChargeCapacity": 4_900, "DesignCapacity": 6_250,
                    ],
                ], sources: []))
        XCTAssertEqual(battery.percentage, 100)
        XCTAssertEqual(battery.healthPercentage, 80)
        XCTAssertEqual(battery.chargeState, .fullyCharged)
    }

    func testNormalizedCapacityNeverBecomesMilliampHoursOrHealth() throws {
        let battery = try XCTUnwrap(
            BatteryReader.parse(
                [
                    "BatteryInstalled": true, "CurrentCapacity": 80, "MaxCapacity": 100,
                    "DesignCapacity": 6_000,
                ], sources: []))
        XCTAssertEqual(battery.percentage, 80)
        XCTAssertNil(battery.fullChargeCapacityMAh)
        XCTAssertNil(battery.healthPercentage)
        XCTAssertEqual(battery.chargeState, .unknown)
    }

    func testReportedZeroIsPreservedAndMissingBatteryValuesStayUnknown() throws {
        let battery = try XCTUnwrap(
            BatteryReader.parse(
                [
                    "BatteryInstalled": true, "ExternalConnected": false,
                    "CurrentCapacity": 0, "MaxCapacity": 100, "Voltage": 12_000, "Amperage": 0,
                    "CycleCount": 0,
                ], sources: []))
        XCTAssertEqual(battery.percentage, 0)
        XCTAssertEqual(battery.cycleCount, 0)
        XCTAssertEqual(battery.watts, 0)
        let missing = try XCTUnwrap(BatteryReader.parse(["BatteryInstalled": true], sources: []))
        XCTAssertNil(missing.percentage)
        XCTAssertNil(missing.cycleCount)
        XCTAssertNil(missing.watts)
    }

    func testUnpluggingSuppressesStaleChargingAndTimeToFull() throws {
        var properties = properties
        properties["ExternalConnected"] = false
        properties["Amperage"] = -1_000
        let battery = try XCTUnwrap(BatteryReader.parse(properties, sources: [source]))
        XCTAssertEqual(battery.chargeState, .discharging)
        XCTAssertEqual(battery.watts, -12)
        XCTAssertNil(battery.minutesToFull)
    }

    func testConnectedNotChargingDoesNotAssumeFullOrChargingFromPercentage() throws {
        var properties = properties
        properties["IsCharging"] = false
        properties["CurrentCapacity"] = 100
        properties["Amperage"] = 0
        let battery = try XCTUnwrap(BatteryReader.parse(properties, sources: []))
        XCTAssertEqual(battery.chargeState, .notCharging)
        XCTAssertEqual(battery.watts, 0)
        XCTAssertNil(battery.minutesToFull)
        XCTAssertNil(battery.minutesToEmpty)
    }

    func testSignedCurrentAndContradictoryDirectionAreHandled() {
        var properties = properties
        properties["ExternalConnected"] = false
        properties["Amperage"] = UInt64(bitPattern: -1_000)
        XCTAssertEqual(BatteryReader.parse(properties, sources: [])?.watts, -12)
        properties["Amperage"] = UInt32(bitPattern: -1_000)
        XCTAssertEqual(BatteryReader.parse(properties, sources: [])?.watts, -12)
        properties["Amperage"] = 1_000
        XCTAssertNil(BatteryReader.parse(properties, sources: [])?.watts)
        properties["ExternalConnected"] = true
        properties["Amperage"] = -1_000
        XCTAssertNil(BatteryReader.parse(properties, sources: [])?.watts)
    }

    func testPluggedInBatteryCanSupplyPowerWithoutShowingStaleBatteryTime() throws {
        var properties = properties
        properties["IsCharging"] = false
        properties["Amperage"] = -500
        var source = source
        source[kIOPSIsChargingKey] = false
        source[kIOPSTimeToEmptyKey] = 120
        let battery = try XCTUnwrap(BatteryReader.parse(properties, sources: [source]))
        XCTAssertEqual(battery.chargeState, .discharging)
        XCTAssertEqual(battery.watts, -6)
        XCTAssertNil(battery.minutesToEmpty)
    }

    func testMalformedValuesAndTimeSentinelsRemainUnavailable() throws {
        for invalid: Any in [-1, Double.nan, Double.infinity, UInt64.max, true, "80"] {
            let battery = try XCTUnwrap(
                BatteryReader.parse(
                    [
                        "BatteryInstalled": true, "CurrentCapacity": invalid, "MaxCapacity": 100,
                        "NominalChargeCapacity": invalid, "DesignCapacity": invalid, "CycleCount": invalid,
                        "Voltage": invalid,
                    ], sources: []))
            XCTAssertNil(battery.percentage)
            XCTAssertNil(battery.healthPercentage)
            XCTAssertNil(battery.cycleCount)
            XCTAssertNil(battery.voltage)
        }
        for invalid: Any in [-1, 0, 65_535, Double.infinity, true, "45"] {
            var source = source
            source[kIOPSTimeToFullChargeKey] = invalid
            XCTAssertNil(BatteryReader.parse(properties, sources: [source])?.minutesToFull)
        }
        XCTAssertNil(
            BatteryReader.parse(
                ["BatteryInstalled": true, "CurrentCapacity": 101, "MaxCapacity": 100],
                sources: [])?.percentage)
    }

    func testHealthConditionUsesExplicitServiceWarning() {
        var source = source
        source[kIOPSBatteryHealthConditionKey] = kIOPSPermanentFailureValue
        XCTAssertEqual(BatteryReader.parse(properties, sources: [source])?.healthCondition, "需要更换")
    }

    func testOlderSnapshotsDecodeAndBatterySurvivesRoundTripAndLiveUpdate() throws {
        let old = Data(#"{"systemWatts":10,"sampledAt":0}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(SystemPowerReading.self, from: old).battery)
        let power = SystemPowerReader.parse(
            ["SystemLoad": 10_000], externalConnected: true,
            batteryProperties: properties, powerSources: [source])
        let decoded = try JSONDecoder().decode(SystemPowerReading.self, from: JSONEncoder().encode(power))
        XCTAssertEqual(decoded.battery?.percentage, 75)
        XCTAssertEqual(decoded.battery?.healthPercentage, 80)
        XCTAssertTrue(decoded.report.contains("内置电池"))
        let updated = ScanSnapshot(devices: []).updatingLiveMetrics(
            LiveMetricsSnapshot(networkDevices: [], systemPower: power))
        XCTAssertEqual(updated.systemPower?.battery?.percentage, 75)
        XCTAssertNil(updated.resettingLiveMetrics().systemPower)
    }
}
