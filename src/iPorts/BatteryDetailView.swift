import PortsCore
import SwiftUI

struct BatteryDetailView: View {
    let battery: BatteryReading?
    @State private var showsDetails = false

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Label("内置电池", systemImage: battery?.symbol ?? "battery.0percent")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(battery?.chargeState.title ?? "电池信息未读取")
                    .font(.system(size: 10)).foregroundStyle(stateColor)
            }
            HStack(alignment: .top, spacing: 16) {
                metric(
                    "当前电量", value: battery?.percentage.map { String(format: "%.0f%%", $0) },
                    note: remainingTime)
                metric(
                    "容量健康度 · 估算", value: battery?.healthPercentage.map { String(format: "%.1f%%", $0) },
                    note: battery?.healthCondition ?? "健康状态未提供")
                metric("循环次数", value: battery?.cycleCount.map { "\($0) 次" }, note: "系统报告值")
            }
            if let percentage = battery?.percentage {
                GeometryReader { geometry in
                    Capsule().fill(Palette.raised)
                        .overlay(alignment: .leading) {
                            Capsule().fill(percentage < 20 ? Color.orange : Palette.accent)
                                .frame(width: geometry.size.width * min(1, max(0, percentage / 100)))
                        }
                }.frame(height: 5).accessibilityLabel("电池电量 \(Int(percentage))%")
            }
            if let battery {
                DisclosureGroup("电池详情", isExpanded: $showsDetails) {
                    VStack(spacing: 8) {
                        row("满充容量", battery.fullChargeCapacityMAh.map { String(format: "%.0f mAh", $0) })
                        row("设计容量", battery.designCapacityMAh.map { String(format: "%.0f mAh", $0) })
                        row("电压", battery.voltage.map { String(format: "%.2f V", $0) })
                        row("电流", battery.currentMA.map { String(format: "%+.0f mA", $0) })
                        row("温度", battery.temperatureCelsius.map { String(format: "%.1f °C", $0) })
                        row("电池功率 · 电压 × 电流", battery.watts.map { String(format: "%+.2f W", $0) })
                        row("预计充满", battery.minutesToFull.map(Self.duration))
                        row("预计续航", battery.minutesToEmpty.map(Self.duration))
                        Text("电池功率正值为充电、负值为放电；与整机负载分别显示。预计时间仅在对应充放电状态下有效。")
                            .font(.system(size: 9)).foregroundStyle(Palette.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading).lineSpacing(3)
                    }.padding(.top, 12)
                }.font(.system(size: 10)).foregroundStyle(Palette.secondary)
                Text("健康度按满充容量 ÷ 设计容量计算，可能与“系统设置”的最大容量百分比不同。")
                    .font(.system(size: 9)).foregroundStyle(Palette.secondary).lineSpacing(3)
            } else {
                Text("尚未读取到内置电池信息。电量、健康度与充电状态均保持未知，不显示为 0。")
                    .font(.system(size: 10)).foregroundStyle(Palette.secondary).lineSpacing(3)
            }
        }.padding(16).background(Palette.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.line, lineWidth: 1))
    }

    private var stateColor: Color {
        guard let battery, battery.chargeState != .unknown else { return Palette.secondary }
        return battery.chargeState == .discharging ? .orange : Palette.accent
    }

    private var remainingTime: String {
        if let minutes = battery?.minutesToFull { return "预计 \(Self.duration(minutes))充满" }
        if let minutes = battery?.minutesToEmpty { return "预计可用 \(Self.duration(minutes))" }
        return "预计时间未提供 / 不适用"
    }

    private func metric(_ title: String, value: String?, note: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 10)).foregroundStyle(Palette.secondary)
            Text(value ?? "未提供")
                .font(.system(size: value == nil ? 17 : 23, weight: .medium, design: .rounded))
                .monospacedDigit()
            Text(note).font(.system(size: 9)).foregroundStyle(Palette.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ title: String, _ value: String?) -> some View {
        HStack(alignment: .top) {
            Text(title).foregroundStyle(Palette.secondary)
            Spacer()
            Text(value ?? "系统未提供 / 不适用").textSelection(.enabled)
        }.font(.system(size: 11))
    }

    private static func duration(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) 分钟" }
        let remainder = minutes % 60
        return "\(minutes / 60) 小时" + (remainder > 0 ? " \(remainder) 分钟" : "")
    }
}
