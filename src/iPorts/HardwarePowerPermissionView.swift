import SwiftUI

struct HardwarePowerPermissionView: View {
    @ObservedObject var access: HardwarePowerAccess

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("硬件功率读取", systemImage: "bolt.shield")
                    .font(.system(size: 12, weight: .semibold))
                Text(access.state.title).font(.system(size: 10)).foregroundStyle(Palette.secondary)
                Spacer()
                if access.state == .ready || access.state == .needsApproval || access.state == .needsUpdate {
                    Button("关闭") { Task { await access.disable() } }
                        .disabled(access.isChanging)
                }
                if access.state == .needsApproval {
                    Button("打开系统设置") { access.openSettings() }
                } else if access.state != .ready {
                    Button(access.isChanging ? "正在启用…" : access.state == .needsUpdate ? "更新并授权…" : "启用并授权…") {
                        Task { await access.enable() }
                    }.disabled(access.isChanging)
                }
            }
            Text(access.detail).font(.system(size: 10)).foregroundStyle(Palette.secondary)
            Text("仅采集系统支持的功率指标；授权无法补齐未提供的内存、存储、风扇或端口功率。关闭面板后停止采样。")
                .font(.system(size: 10)).foregroundStyle(Palette.secondary)
        }.buttonStyle(.bordered).padding(12)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 10))
    }
}
