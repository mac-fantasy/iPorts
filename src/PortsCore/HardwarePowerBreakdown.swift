import Foundation
import PowerSupport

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
    public var watts: Double? = nil
    public var needsAuthorization: Bool = false

    public var statusTitle: String {
        if let watts { return String(format: "%.2f W", watts) }
        return needsAuthorization ? "需要授权" : "系统未提供"
    }
}

/// Keep system telemetry, estimated component rails and USB allocations distinct.
public struct HardwarePowerBreakdown: Sendable {
    public let systemWatts: Double?
    public let components: [HardwarePowerItem]
    public let ports: [HardwarePowerItem]

    public var readableCount: Int { components.filter { $0.watts != nil }.count }
    public var unreadableCount: Int { components.count + ports.count - readableCount }
    public var unattributedWatts: Double? { systemWatts }

    public init(
        power: SystemPowerReading?, connections: [PortConnection], profile: MacModelProfile?,
        reading: HardwarePowerReading? = nil, accessEnabled: Bool = false
    ) {
        systemWatts = power?.systemWatts
        components = [
            Self.powerComponent(.cpu, "CPU", "cpu", reading, accessEnabled),
            Self.powerComponent(.gpu, "GPU", "square.3.layers.3d", reading, accessEnabled),
            Self.powerComponent(.ane, "神经引擎", "brain", reading, accessEnabled),
            Self.powerComponent(.memory, "内存", "memorychip", reading, accessEnabled),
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
            "已读取独立功率：\(readableCount) 项；无法读取：\(unreadableCount) 项。",
            "未归属功率：\(unattributedWatts.map { String(format: "%.2f W", $0) } ?? "无法计算（整机负载未提供）")",
            "部件功率为 powermetrics 系统估算，与整机遥测口径不同，不直接相减或计算占比；未读取不代表 0 W。",
        ]
        for item in components + ports {
            lines.append("\(item.title)：\(item.statusTitle)。\(item.unavailableReason)")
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

    private static func powerComponent(
        _ component: PowerComponent, _ title: String, _ symbol: String,
        _ reading: HardwarePowerReading?, _ accessEnabled: Bool
    ) -> HardwarePowerItem {
        let watts = reading?.watts[component]
        let needsAuthorization = !accessEnabled
        let reason: String
        if watts != nil {
            reason = "系统 powermetrics 估算功率；不是独立电表实测，不与整机遥测直接相减。"
        } else if needsAuthorization {
            reason = "请启用硬件功率读取；授权后仅显示此机型和系统提供的指标。"
        } else {
            reason = "尚未取得独立功率；请查看采集状态。此机型或系统可能不提供该指标。"
        }
        return HardwarePowerItem(
            id: component.rawValue, title: title, symbol: symbol, detail: "", unavailableReason: reason,
            allocations: [], watts: watts, needsAuthorization: needsAuthorization)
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
