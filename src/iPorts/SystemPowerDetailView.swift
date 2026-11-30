import PortsCore
import SwiftUI

struct SystemPowerDetailView: View {
    @ObservedObject var store: PortStore
    @State private var selectedHardwareID: String?
    @State private var showsDetails = false

    var body: some View {
        let breakdown = store.hardwarePowerBreakdown
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                HardwarePowerPermissionView(access: store.hardwarePowerAccess)
                PowerFlowDiagram(
                    power: store.snapshot.systemPower, breakdown: breakdown,
                    computerSymbol: store.modelProfile?.family.symbol ?? "desktopcomputer",
                    showsBattery: showsBattery,
                    selectedHardwareID: $selectedHardwareID)
                if showsBattery { BatteryDetailView(battery: store.snapshot.systemPower?.battery) }
                distribution(breakdown)
                if let selectedHardwareID {
                    if selectedHardwareID == "ports" {
                        hardwareSection("USB 与外接端口", items: breakdown.ports)
                    } else if let item = breakdown.components.first(where: { $0.id == selectedHardwareID }) {
                        hardwareSection("读取说明", items: [item])
                    }
                }
                DisclosureGroup("所有硬件与端口的读取详情", isExpanded: $showsDetails) {
                    VStack(alignment: .leading, spacing: 16) {
                        hardwareSection("电脑硬件", items: breakdown.components)
                        hardwareSection("USB 与外接端口", items: breakdown.ports)
                    }.padding(.top, 12)
                }.font(.system(size: 11)).foregroundStyle(Palette.secondary)
                sourceDetails
            }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var showsBattery: Bool {
        store.snapshot.systemPower?.battery != nil
            || [.macBook, .macBookAir, .macBookPro].contains(store.modelProfile?.family ?? .unknown)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Button {
                store.showsSystemPower = false
                store.selectedPortID = nil
            } label: {
                Image(systemName: "arrow.left").frame(width: 28, height: 28)
                    .background(Palette.raised, in: RoundedRectangle(cornerRadius: 8))
            }.buttonStyle(.plain).help("返回端口与设备").accessibilityLabel("返回端口与设备")
            VStack(alignment: .leading, spacing: 5) {
                Text("功率流向").font(.system(size: 20, weight: .semibold))
                Text("从电源到电脑，查看功率去向")
                    .font(.system(size: 11)).foregroundStyle(Palette.secondary)
            }
            Spacer()
            Text(store.isVisible ? "每秒读取" : "采样已暂停")
                .font(.system(size: 10)).foregroundStyle(Palette.secondary)
            Button {
                store.copySystemPower()
            } label: {
                Image(systemName: "doc.on.doc").frame(width: 28, height: 28)
                    .background(Palette.raised, in: RoundedRectangle(cornerRadius: 8))
            }.buttonStyle(.plain).disabled(store.systemPowerReport == nil)
                .help("复制功率与硬件读取详情").accessibilityLabel("复制整机功率与硬件分布")
        }
    }

    private func distribution(_ breakdown: HardwarePowerBreakdown) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("未归属功率", systemImage: "questionmark.circle")
                    .font(.system(size: 11)).foregroundStyle(Palette.secondary)
                Text(breakdown.unattributedWatts.map { String(format: "%.2f W", $0) } ?? "无法计算")
                    .font(.system(size: 19, weight: .medium, design: .rounded)).monospacedDigit()
                Spacer()
                Text("\(breakdown.unreadableCount) 项无法读取")
                    .font(.system(size: 10)).foregroundStyle(.orange)
            }
            Text("部件功率为系统估算，与整机遥测口径不同，不直接相减或绘制占比。未读取不代表 0 W；这里保留未做分摊的整机负载。")
                .font(.system(size: 10)).foregroundStyle(Palette.secondary).lineSpacing(3)
        }.padding(14).background(Palette.surface, in: RoundedRectangle(cornerRadius: 10))
    }

    private func hardwareSection(_ title: String, items: [HardwarePowerItem]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 11, weight: .semibold)).padding(.bottom, 6)
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Image(systemName: item.symbol).frame(width: 16).foregroundStyle(Palette.secondary)
                        Text(item.title).font(.system(size: 11, weight: .medium))
                        Spacer(minLength: 8)
                        Text(item.statusTitle).font(.system(size: 10))
                            .foregroundStyle(item.watts == nil ? Color.orange : Palette.accent)
                    }
                    Text(item.unavailableReason).font(.system(size: 10)).foregroundStyle(Palette.secondary)
                    if !item.detail.isEmpty {
                        Text(item.detail).font(.system(size: 10)).foregroundStyle(Palette.secondary)
                    }
                    ForEach(item.allocations) { allocation in
                        Text(
                            "\(allocation.deviceName) · 分配 \(String(format: "%.2f W", allocation.watts))（非实测）"
                        )
                        .font(.system(size: 10)).foregroundStyle(Palette.secondary)
                    }
                }.fixedSize(horizontal: false, vertical: true).padding(.vertical, 9)
                Rectangle().fill(Palette.line).frame(height: 1)
            }
            if items.isEmpty {
                Text("暂无可列出的外接端口；未检测到设备不代表端口功率为 0 W。")
                    .font(.system(size: 10)).foregroundStyle(Palette.secondary)
            }
        }
    }

    private var sourceDetails: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let power = store.snapshot.systemPower {
                HStack {
                    Text("外部电源：\(power.externalConnected.map { $0 ? "已连接" : "未连接" } ?? "系统未提供")")
                    Spacer()
                    Text("读取于 \(power.sampledAt.formatted(date: .omitted, time: .standard))")
                }
                if let reason = power.unavailableReason { Text(reason) }
            } else {
                Text(store.isVisible ? "正在读取可用的功率遥测…" : "打开面板后读取可用的功率遥测。")
            }
            Text("外部输入可能包含电池充电，图中连线仅示意连接关系。USB 分配额度不计入实际功率。所有数值为系统遥测，非插座实测。")
            Text("整机遥测无需管理员权限；部件功率需在上方启用系统辅助服务。点击节点查看指标来源与限制。")
        }.font(.system(size: 10)).foregroundStyle(Palette.secondary).lineSpacing(3)
    }
}

private struct PowerFlowNode: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let reason: String
    var watts: Double? = nil
    var statusTitle: String = "系统未提供"
}

private struct PowerFlowDiagram: View {
    let power: SystemPowerReading?
    let breakdown: HardwarePowerBreakdown
    let computerSymbol: String
    let showsBattery: Bool
    @Binding var selectedHardwareID: String?

    private let computerColor = Color(red: 0.48, green: 0.70, blue: 1)
    private let leafWidth: CGFloat = 172
    private let diagramHeight: CGFloat = 417

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Circle().fill(Palette.accent).frame(width: 5, height: 5)
                Text("电源与负载").font(.system(size: 10, weight: .medium))
                Spacer()
                Text("— 系统读数     ╌ 功率未知")
                    .font(.system(size: 9)).foregroundStyle(Palette.secondary)
            }.padding(.horizontal, 4).padding(.bottom, 10)
            GeometryReader { geometry in
                let width = geometry.size.width
                let sourceX: CGFloat = 58
                let computerX = width * 0.40
                let middleY = diagramHeight / 2
                let sourceY: CGFloat = showsBattery ? 91 : middleY
                ZStack {
                    curve(
                        from: CGPoint(x: sourceX + 48, y: sourceY),
                        to: CGPoint(x: computerX - 66, y: middleY)
                    ).stroke(
                        hasInputReading ? Palette.accent.opacity(0.65) : Palette.secondary.opacity(0.3),
                        style: StrokeStyle(
                            lineWidth: hasInputReading ? 5 : 1.5, lineCap: .round,
                            dash: hasInputReading ? [] : [3, 5]))
                    ForEach(Array(destinations.enumerated()), id: \.element.id) { index, item in
                        let y = CGFloat(index) * 51 + 30
                        curve(
                            from: CGPoint(x: computerX + 66, y: middleY),
                            to: CGPoint(x: width - leafWidth, y: y)
                        ).stroke(
                            selectedHardwareID == item.id
                                ? computerColor.opacity(0.7) : Palette.secondary.opacity(0.30),
                            style: StrokeStyle(
                                lineWidth: item.watts == nil ? 1.5 : 2.5, lineCap: .round,
                                dash: item.watts == nil ? [3, 5] : []))
                        hardwareNode(item)
                            .frame(width: leafWidth, height: 42)
                            .position(x: width - leafWidth / 2, y: y)
                    }
                    if showsBattery {
                        if power?.battery?.watts != 0 {
                            batteryConnection(sourceX: sourceX, computerX: computerX, middleY: middleY)
                        }
                        batteryNode.position(x: sourceX, y: 292)
                    }
                    sourceNode.position(x: sourceX, y: sourceY)
                    computerNode.position(x: computerX, y: middleY)
                }
            }.frame(height: diagramHeight)
        }.padding(16)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.line, lineWidth: 1))
    }

    private var hasInputReading: Bool { power?.externalConnected == true && power?.inputWatts != nil }

    private var batteryColor: Color {
        guard let battery = power?.battery, battery.chargeState != .unknown else { return Palette.secondary }
        return battery.chargeState == .discharging ? .orange : Palette.accent
    }

    private var batteryNode: some View {
        VStack(spacing: 7) {
            Image(systemName: power?.battery?.symbol ?? "battery.0percent")
                .font(.system(size: 27)).foregroundStyle(batteryColor)
            Text("内置电池").font(.system(size: 11, weight: .medium))
            Text(power?.battery?.percentage.map { String(format: "%.0f%%", $0) } ?? "无法读取")
                .font(
                    .system(
                        size: power?.battery?.percentage == nil ? 12 : 22,
                        weight: .medium, design: .rounded)
                ).monospacedDigit()
                .foregroundStyle(batteryColor)
            Text(power?.battery?.chargeState.title ?? "状态未提供")
                .font(.system(size: 9)).foregroundStyle(Palette.secondary)
            Text(power?.battery?.watts.map { String(format: "%+.2f W", $0) } ?? "功率未提供")
                .font(.system(size: 10)).monospacedDigit().foregroundStyle(Palette.secondary)
        }.frame(width: 112).accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func batteryConnection(sourceX: CGFloat, computerX: CGFloat, middleY: CGFloat) -> some View {
        let charging = power?.battery?.chargeState == .charging
        let measured = power?.battery?.watts.map { $0 != 0 } ?? false
        let end =
            charging
            ? CGPoint(x: sourceX, y: 218) : CGPoint(x: computerX - 66, y: middleY + 30)
        let start =
            charging
            ? CGPoint(x: sourceX, y: 165) : CGPoint(x: sourceX + 48, y: 292)
        curve(from: start, to: end).stroke(
            measured ? batteryColor.opacity(0.75) : Palette.secondary.opacity(0.3),
            style: StrokeStyle(
                lineWidth: measured ? 3 : 1.5, lineCap: .round,
                dash: measured ? [] : [3, 5]))
        if measured {
            Image(systemName: charging ? "chevron.down" : "chevron.right")
                .font(.system(size: 11, weight: .bold)).foregroundStyle(batteryColor)
                .position(x: charging ? end.x : end.x - 6, y: charging ? end.y - 5 : end.y)
        }
    }

    private var sourceNode: some View {
        VStack(spacing: 10) {
            Image(systemName: "powerplug.fill").font(.system(size: 29, weight: .light))
                .foregroundStyle(hasInputReading ? Palette.accent : Palette.secondary)
                .frame(width: 54, height: 54)
                .background(
                    Palette.accent.opacity(hasInputReading ? 0.09 : 0.025),
                    in: RoundedRectangle(cornerRadius: 16))
            Text("外部电源").font(.system(size: 11, weight: .medium))
            Text(
                power?.inputWatts.map { String(format: "%.2f W", $0) }
                    ?? (power?.externalConnected == false ? "未连接" : "无法读取")
            )
            .font(.system(size: hasInputReading ? 19 : 11, weight: .medium, design: .rounded))
            .foregroundStyle(hasInputReading ? Palette.accent : Palette.secondary).monospacedDigit()
            Text("输入功率").font(.system(size: 9)).foregroundStyle(Palette.secondary)
        }.frame(width: 110)
            .accessibilityElement(children: .combine)
    }

    private var computerNode: some View {
        VStack(spacing: 12) {
            Image(systemName: computerSymbol).font(.system(size: 38, weight: .light))
                .foregroundStyle(computerColor).frame(height: 45)
            Text("这台 Mac").font(.system(size: 12, weight: .medium))
            Text(power?.systemWatts.map { String(format: "%.2f W", $0) } ?? "无法读取")
                .font(.system(size: power?.systemWatts == nil ? 15 : 24, weight: .medium, design: .rounded))
                .foregroundStyle(computerColor).monospacedDigit()
            Text("整机负载").font(.system(size: 9)).foregroundStyle(Palette.secondary)
        }.frame(width: 132, height: 164)
            .background(Palette.raised.opacity(0.8), in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(computerColor.opacity(0.25), lineWidth: 1))
            .accessibilityElement(children: .combine)
    }

    private func hardwareNode(_ item: PowerFlowNode) -> some View {
        let selected = selectedHardwareID == item.id
        return Button {
            selectedHardwareID = selected ? nil : item.id
        } label: {
            HStack(spacing: 9) {
                Image(systemName: item.symbol).font(.system(size: 14))
                    .foregroundStyle(selected ? computerColor : Palette.secondary).frame(width: 20)
                Text(item.title).font(.system(size: 11, weight: .medium))
                Spacer(minLength: 0)
                Text(item.statusTitle).font(.system(size: 9))
                    .foregroundStyle(item.watts == nil ? Color.orange.opacity(0.85) : Palette.accent)
            }.padding(.horizontal, 11).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    selected ? computerColor.opacity(0.09) : Palette.raised.opacity(0.55),
                    in: RoundedRectangle(cornerRadius: 10)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(selected ? computerColor.opacity(0.45) : Palette.line, lineWidth: 1))
        }.buttonStyle(.plain).help(item.reason)
            .accessibilityLabel("\(item.title)，\(item.statusTitle)。点击查看详情")
    }

    private var destinations: [PowerFlowNode] {
        breakdown.components.map {
            PowerFlowNode(
                id: $0.id, title: $0.title, symbol: $0.symbol, reason: $0.unavailableReason,
                watts: $0.watts, statusTitle: $0.statusTitle)
        } + [
            PowerFlowNode(
                id: "ports", title: "USB / 外接", symbol: "cable.connector",
                reason: "端口实时功率无法读取，点击查看各端口及 USB 分配额度。")
        ]
    }

    private func curve(from start: CGPoint, to end: CGPoint) -> Path {
        Path { path in
            path.move(to: start)
            let middle = (start.x + end.x) / 2
            path.addCurve(
                to: end, control1: CGPoint(x: middle, y: start.y),
                control2: CGPoint(x: middle, y: end.y))
        }
    }
}
