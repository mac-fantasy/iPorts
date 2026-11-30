import Foundation

public struct HardwarePowerAllocation: Identifiable, Sendable {
    public let id: String
    public let deviceName: String
    public let watts: Double
}

public struct HardwarePowerItem: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let symbol: String
    public let detail: String
    public let unavailableReason: String
    public let allocations: [HardwarePowerAllocation]
}

/// Availability is explicit: the current readers expose system power and USB allocation,
/// but neither is a measurement of an individual component's consumption.
public struct HardwarePowerBreakdown: Sendable {
    public let systemWatts: Double?
    public let components: [HardwarePowerItem]
    public let ports: [HardwarePowerItem]

    public var unreadableCount: Int { components.count + ports.count }
    public var unattributedWatts: Double? { systemWatts }

    public init(power: SystemPowerReading?, connections: [PortConnection], profile: MacModelProfile?) {
        systemWatts = power?.systemWatts
        components = [
            Self.component("cpu", "CPU", "cpu", "当前采集接口未提供 CPU 的独立功率。"),
            Self.component("gpu", "GPU", "square.3.layers.3d", "当前采集接口未提供 GPU 的独立功率。"),
            Self.component("memory", "内存", "memorychip", "当前采集接口未提供内存的独立功率。"),
            Self.component("storage", "内置存储", "internaldrive", "当前采集接口未提供内置存储的独立功率。"),
            Self.component("fans", "风扇", "fan", "当前采集接口未提供风扇功率；转速不能换算为瓦数。"),
            Self.component("other", "其他硬件", "desktopcomputer", "显示、网络、主板等电路未取得独立功率。"),
        ]

        let external = connections.filter { !$0.isInternal && $0.primary?.kind.isWireless != true }
        let physicalPorts = (profile?.ports ?? []).filter {
            !$0.isLogical && [.usbA, .usbC, .usb, .thunderbolt, .thunderbolt2].contains($0.connector)
        }
        let physicalIDs = Set(physicalPorts.map(\.id))
        var portItems = physicalPorts.map { port in
            let attached = external.filter { $0.portID == port.id }
            return Self.port(
                id: "port:\(port.id)", title: port.title, connections: attached,
                detail: attached.compactMap { $0.primary?.name }.joined(separator: "、"))
        }
        // Reuse the connection grouping so a dock and its functions are one port, and
        // retain unmapped connections without inventing a physical USB port number.
        portItems += external.filter {
            !physicalIDs.contains($0.portID ?? "") && !$0.devices.isEmpty
        }.map { connection in
            let mappedPort = profile?.ports.first { $0.id == connection.portID && !$0.isLogical }
            return Self.port(
                id: "connection:\(connection.id)",
                title: mappedPort?.title ?? "\(connection.primary?.kind.title ?? "外接") · 位置未确定",
                connections: [connection], detail: connection.primary?.name ?? "外接设备")
        }
        ports = portItems
    }

    public var report: String {
        var lines = [
            "硬件功率分布",
            "已读取独立功率：0 项；无法读取：\(unreadableCount) 项。",
            "未归属功率：\(unattributedWatts.map { String(format: "%.2f W", $0) } ?? "无法计算（整机负载未提供）")",
            "当前采集接口未取得各部件独立功率，整机负载全部标为未归属；未读取不代表 0 W。",
        ]
        for item in components + ports {
            lines.append("\(item.title)：无法读取。\(item.unavailableReason)")
            if !item.detail.isEmpty { lines.append("  \(item.detail)") }
            for allocation in item.allocations {
                lines.append(
                    "  \(allocation.deviceName)：USB 分配 \(String(format: "%.2f W", allocation.watts))（非实测，不计入分布）"
                )
            }
        }
        lines.append("未归属包含未读取的硬件耗电及统计差异，不等于某个部件的功率或电源损耗。外部输入不作为分布基数。")
        return lines.joined(separator: "\n")
    }

    private static func component(_ id: String, _ title: String, _ symbol: String, _ reason: String)
        -> HardwarePowerItem
    {
        HardwarePowerItem(
            id: id, title: title, symbol: symbol, detail: "", unavailableReason: reason, allocations: [])
    }

    private static func port(id: String, title: String, connections: [PortConnection], detail: String)
        -> HardwarePowerItem
    {
        var seen = Set<String>()
        let allocations = connections.flatMap(\.devices).compactMap { device -> HardwarePowerAllocation? in
            guard device.kind == .usb, let budget = device.power, seen.insert(device.id).inserted else {
                return nil
            }
            return HardwarePowerAllocation(id: device.id, deviceName: device.name, watts: budget.watts)
        }
        return HardwarePowerItem(
            id: id, title: title, symbol: "cable.connector",
            detail: detail.isEmpty ? "未观察到设备；不代表功率为 0 W。" : detail,
            unavailableReason: "当前采集接口未提供此端口的实时功率。",
            allocations: allocations)
    }
}
