import Foundation
import PowerSupport
import XCTest

@testable import PortsCore

final class HardwarePowerTests: XCTestCase {
    private func breakdown(
        devices: [PortDevice] = [], power: SystemPowerReading? = SystemPowerReading(systemWatts: 10),
        identifier: String = "Mac14,12"
    ) -> HardwarePowerBreakdown {
        let machine = MachineInfo(identifier: identifier)
        let profile = MacModelCatalog.resolvedProfile(machine: machine, devices: devices)
        let associations = PortMapper.associations(devices: devices, machine: machine, profile: profile)
        let connections = PortConnectionBuilder.build(
            devices: devices, machine: machine, profile: profile, associations: associations)
        return HardwarePowerBreakdown(power: power, connections: connections, profile: profile)
    }

    func testUnattributedPowerUsesSystemLoadAndNeverExternalInput() {
        let value = breakdown(power: SystemPowerReading(systemWatts: 10, inputWatts: 30))
        XCTAssertEqual(value.systemWatts, 10)
        XCTAssertEqual(value.unattributedWatts, 10)
        XCTAssertEqual(value.components.map(\.title), ["CPU", "GPU", "神经引擎", "内存", "内置存储", "风扇", "其他硬件"])
        XCTAssertTrue(value.components.allSatisfy { !$0.unavailableReason.isEmpty })
        XCTAssertTrue(value.report.contains("未归属功率：10.00 W"))
        XCTAssertTrue(value.report.contains("未读取不代表 0 W"))
        XCTAssertFalse(value.report.contains("30.00 W"))
    }

    func testMissingSystemPowerStaysUnknownWhileReportedZeroRemainsZero() {
        for power in [nil, SystemPowerReading(systemWatts: nil, inputWatts: 30)] {
            let value = breakdown(power: power)
            XCTAssertNil(value.unattributedWatts)
            XCTAssertTrue(value.report.contains("未归属功率：无法计算"))
            XCTAssertTrue(value.report.contains("CPU：需要授权"))
        }
        XCTAssertEqual(breakdown(power: SystemPowerReading(systemWatts: 0)).unattributedWatts, 0)
    }

    func testDockAllocationsRemainSeparateFromMeasuredPowerAndShareOnePort() throws {
        let hub = PortDevice(
            id: "hub", kind: .usb, name: "Dock", subtitle: "", connection: "5 Gb/s",
            fields: [DeviceField("设备信息", "设备类型", "USB 集线器")],
            power: PowerBudget(milliamps: 500), route: PortRoute(connector: .usbC, number: 1))
        let child = PortDevice(
            id: "child", kind: .usb, name: "Keyboard", subtitle: "", connection: "12 Mb/s",
            parentID: "hub", power: PowerBudget(milliamps: 100))
        let disk = PortDevice(
            id: "disk", kind: .storage, name: "SSD", subtitle: "", connection: "USB", parentID: "hub")
        let value = breakdown(devices: [hub, child, disk, child])
        let occupied = value.ports.filter { !$0.allocations.isEmpty }
        XCTAssertEqual(occupied.count, 1)
        let port = try XCTUnwrap(occupied.first)
        XCTAssertEqual(port.id, "port:rear.usb-c.1")
        XCTAssertEqual(port.allocations.map(\.watts), [2.5, 0.5])
        XCTAssertEqual(Set(port.allocations.map(\.id)), ["hub", "child"])
        XCTAssertEqual(value.unattributedWatts, 10)
        XCTAssertTrue(value.report.contains("USB 分配 2.50 W（非实测，不计入分布）"))
        XCTAssertFalse(value.report.contains("3.00 W"))
    }

    func testUnobservedPhysicalUSBPortsAreExplicitlyUnreadable() {
        let value = breakdown()
        XCTAssertEqual(value.ports.count, 6)
        XCTAssertTrue(value.ports.allSatisfy { $0.detail.contains("未观察到设备") })
        XCTAssertTrue(value.ports.allSatisfy { !$0.unavailableReason.isEmpty && $0.allocations.isEmpty })
        XCTAssertEqual(value.unreadableCount, 13)
        XCTAssertFalse(value.ports.contains { $0.title.contains("电源") })
    }

    func testUnknownTopologyKeepsPortsDistinctWithoutInventingPhysicalNumbers() {
        let devices = [1, 2].map { index in
            PortDevice(
                id: "usb\(index)", kind: .usb, name: "Device \(index)", subtitle: "", connection: "USB",
                route: PortRoute(connector: .usb, number: index, topologyPath: "IOService:/XHC/HS0\(index)"))
        }
        let value = breakdown(devices: devices, identifier: "Mac999,99")
        XCTAssertEqual(value.ports.count, 2)
        XCTAssertEqual(Set(value.ports.map(\.id)).count, 2)
        XCTAssertTrue(value.ports.allSatisfy { $0.title.contains("位置未确定") })
    }

    func testInternalAndWirelessDevicesDoNotBecomeExternalPowerConsumers() {
        let devices = [
            PortDevice(
                id: "internal", kind: .usb, name: "Internal USB", subtitle: "", connection: "USB",
                isInternal: true, power: PowerBudget(milliamps: 500)),
            PortDevice(id: "wifi", kind: .wifi, name: "Wi-Fi", subtitle: "", connection: "Wi-Fi"),
            PortDevice(id: "bt", kind: .bluetooth, name: "Headphones", subtitle: "", connection: "Bluetooth"),
        ]
        let value = breakdown(devices: devices, identifier: "Mac999,99")
        XCTAssertTrue(value.ports.isEmpty)
        XCTAssertEqual(value.unattributedWatts, 10)
        XCTAssertFalse(value.report.contains("USB 分配"))
    }

    func testAuthorizedRailReadingsShowValuesWithoutSubtractingEstimatesFromSystemTelemetry() {
        let value = HardwarePowerBreakdown(
            power: SystemPowerReading(systemWatts: 10), connections: [], profile: nil,
            reading: HardwarePowerReading(watts: [.cpu: 2, .gpu: 0, .ane: 0.1]), accessEnabled: true)
        XCTAssertEqual(value.readableCount, 3)
        XCTAssertEqual(value.unreadableCount, 4)
        XCTAssertEqual(value.unattributedWatts, 10)
        XCTAssertEqual(value.components.first { $0.id == "cpu" }?.statusTitle, "2.00 W")
        XCTAssertEqual(value.components.first { $0.id == "gpu" }?.statusTitle, "0.00 W")
        XCTAssertEqual(value.components.first { $0.id == "memory" }?.statusTitle, "系统未提供")
        XCTAssertTrue(value.report.contains("已读取独立功率：3 项"))
        XCTAssertTrue(value.report.contains("系统估算"))
    }

    func testAuthorizedButMissingMetricsAreDifferentFromPermissionRequests() {
        let value = HardwarePowerBreakdown(
            power: nil, connections: [], profile: nil,
            reading: HardwarePowerReading(watts: [:]), accessEnabled: true)
        XCTAssertEqual(value.readableCount, 0)
        XCTAssertTrue(value.components.allSatisfy { !$0.needsAuthorization })
        XCTAssertFalse(value.report.contains("需要授权"))
    }
}
