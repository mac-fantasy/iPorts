import Combine
import Foundation
import PowerSupport
import ServiceManagement

enum HardwarePowerAccessState: Equatable {
    case disabled, needsApproval, needsUpdate, ready, unavailable

    var title: String {
        switch self {
        case .disabled: "尚未启用"
        case .needsApproval: "等待系统授权"
        case .needsUpdate: "辅助服务需要更新"
        case .ready: "已启用"
        case .unavailable: "服务不可用"
        }
    }
}

@MainActor
protocol PowerServiceManaging {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() async throws
    func openSettings()
}

@MainActor
private struct SystemPowerService: PowerServiceManaging {
    private let service = SMAppService.daemon(plistName: PowerServiceIdentity.plistName)
    var status: SMAppService.Status { service.status }
    func register() throws { try service.register() }
    func unregister() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            service.unregister { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            }
        }
    }
    func openSettings() { SMAppService.openSystemSettingsLoginItems() }
}

@MainActor
final class HardwarePowerAccess: ObservableObject {
    @Published private(set) var state: HardwarePowerAccessState = .disabled
    @Published private(set) var isChanging = false
    @Published private(set) var detail = "启用后可读取系统支持的 CPU、GPU 和神经引擎功率。"
    @Published private(set) var reading: HardwarePowerReading?
    var onReadingChange: ((HardwarePowerReading?) -> Void)?

    private let preferences: UserDefaults
    private let service: any PowerServiceManaging
    private let sample: @Sendable () async throws -> HardwarePowerReading
    private let isInstalled: () -> Bool
    private let helperRequirement: String?
    private let registrationRetryDelay: Duration
    private var monitoring: Task<Void, Never>?
    private var visible = false
    private var generation = UUID()
    private var wantsReadings: Bool { preferences.bool(forKey: "hardware-power.enabled") }

    init(
        preferences: UserDefaults = .standard, service: (any PowerServiceManaging)? = nil,
        sample: @escaping @Sendable () async throws -> HardwarePowerReading = {
            try await PowerServiceClient.read()
        },
        isInstalled: @escaping () -> Bool = {
            Bundle.main.bundleURL.pathExtension == "app"
                && Bundle.main.bundleURL.path.hasPrefix("/Applications/")
        },
        helperRequirement: String? = try? PowerServiceIdentity.requirement(
            for: Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/iPortsPowerHelper")),
        registrationRetryDelay: Duration = .seconds(2)
    ) {
        self.preferences = preferences
        self.service = service ?? SystemPowerService()
        self.sample = sample
        self.isInstalled = isInstalled
        self.helperRequirement = helperRequirement
        self.registrationRetryDelay = registrationRetryDelay
    }

    func refreshState() {
        guard wantsReadings else {
            state = .disabled
            return
        }
        switch service.status {
        case .enabled:
            if let previous = preferences.string(forKey: "hardware-power.helper-requirement"),
                let helperRequirement, previous != helperRequirement
            {
                state = .needsUpdate
                detail = "应用已更新，请更新并授权辅助服务后继续读取。"
            } else {
                state = .ready
            }
        case .requiresApproval: state = .needsApproval
        case .notRegistered: state = .disabled
        case .notFound: state = .unavailable
        @unknown default: state = .unavailable
        }
    }

    func enable() async {
        guard !isChanging else { return }
        guard isInstalled() else {
            detail = "请先将 iPorts.app 安装到“应用程序”，再启用硬件功率读取。"
            state = .unavailable
            return
        }
        isChanging = true
        defer { isChanging = false }
        do {
            refreshState()
            if state == .needsUpdate {
                try await service.unregister()
                // Service Management removal can complete before launchd has
                // released the old registration. Allow that transition to settle.
                try await Task.sleep(for: registrationRetryDelay)
            }
            if service.status != .enabled && service.status != .requiresApproval {
                do {
                    try service.register()
                } catch {
                    if service.status != .enabled && service.status != .requiresApproval {
                        let failure = error as NSError
                        guard failure.domain == "SMAppServiceErrorDomain", failure.code == 1 else {
                            throw error
                        }
                        try await Task.sleep(for: registrationRetryDelay)
                        if service.status != .enabled && service.status != .requiresApproval {
                            try service.register()
                        }
                    }
                }
            }
            preferences.set(true, forKey: "hardware-power.enabled")
            if let helperRequirement {
                preferences.set(helperRequirement, forKey: "hardware-power.helper-requirement")
            }
            refreshState()
            if state == .needsApproval {
                detail = "请在系统设置的“登录项与扩展”中允许 iPorts 后台服务，完成后返回此页。"
                service.openSettings()
            } else if state == .ready {
                detail = "已授权；正在读取此机型支持的硬件功率。"
            } else {
                detail = "系统未找到功率服务，请重新安装完整的 iPorts.app 后重试。"
            }
        } catch {
            detail = "无法启用功率服务：\(error.localizedDescription)"
            state = .unavailable
        }
    }

    func disable() async {
        guard !isChanging else { return }
        isChanging = true
        defer { isChanging = false }
        preferences.set(false, forKey: "hardware-power.enabled")
        preferences.removeObject(forKey: "hardware-power.helper-requirement")
        monitoring?.cancel()
        updateReading(nil)
        state = .disabled
        do {
            if service.status != .notRegistered { try await service.unregister() }
            detail = "已关闭硬件功率读取并注销辅助服务。"
        } catch {
            detail = "已停止读取；服务注销失败，可在系统设置中关闭 iPorts：\(error.localizedDescription)"
        }
        if visible { setVisible(true) }
    }

    func openSettings() { service.openSettings() }

    func setVisible(_ value: Bool) {
        visible = value
        generation = UUID()
        let session = generation
        monitoring?.cancel()
        monitoring = nil
        updateReading(nil)
        guard value else { return }
        refreshState()
        monitoring = Task { [weak self] in
            while let self, visible, generation == session, !Task.isCancelled {
                refreshState()
                let start = ContinuousClock.now
                if state == .ready {
                    do {
                        let next = try await sample()
                        guard visible, generation == session, !Task.isCancelled else { return }
                        updateReading(next)
                        detail =
                            next.watts.isEmpty
                            ? "已授权，但系统未提供可识别的独立功率指标。"
                            : "已读取 \(next.watts.count) 项；功率为系统估算值，支持范围取决于机型。"
                    } catch is CancellationError {
                        return
                    } catch {
                        guard visible, generation == session, !Task.isCancelled else { return }
                        updateReading(nil)
                        detail = error.localizedDescription
                    }
                } else {
                    updateReading(nil)
                }
                let pause = max(Duration.milliseconds(100), .seconds(1) - start.duration(to: .now))
                do { try await Task.sleep(for: pause) } catch { return }
            }
        }
    }

    private func updateReading(_ value: HardwarePowerReading?) {
        reading = value
        onReadingChange?(value)
    }
}

enum PowerServiceClient {
    static func read() async throws -> HardwarePowerReading {
        HardwarePowerReading.parse(try await readRaw())
    }

    static func readRaw() async throws -> Data {
        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/iPortsPowerHelper")
        let requirement = try PowerServiceIdentity.requirement(for: helper)
        let connection = NSXPCConnection(machServiceName: PowerServiceIdentity.name, options: .privileged)
        connection.setCodeSigningRequirement(requirement)
        connection.remoteObjectInterface = NSXPCInterface(with: PowerSamplingService.self)
        let request = PowerSampleRequest(connection: connection)
        return try await withTaskCancellationHandler {
            try await request.read()
        } onCancel: {
            request.finish(.failure(CancellationError()))
        }
    }
}

private struct PowerServiceError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// XPC interruption, cancellation, timeout and reply may race. Only one can
/// complete the request; invalidating the connection also cancels its root child.
final class PowerSampleRequest: @unchecked Sendable {
    private let connection: NSXPCConnection
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Data, Error>?
    private var result: Result<Data, Error>?

    init(connection: NSXPCConnection) { self.connection = connection }

    func read() async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            if let result {
                lock.unlock()
                continuation.resume(with: result)
                return
            }
            self.continuation = continuation
            lock.unlock()
            connection.interruptionHandler = { [weak self] in
                self?.finish(.failure(PowerServiceError(message: "功率服务连接中断，请检查系统设置中的后台服务权限。")))
            }
            connection.invalidationHandler = { [weak self] in
                self?.finish(.failure(PowerServiceError(message: "无法连接功率服务，请检查授权或重新启用。")))
            }
            connection.resume()
            DispatchQueue.global().asyncAfter(deadline: .now() + 8) { [weak self] in
                self?.finish(.failure(PowerServiceError(message: "硬件功率采样超时，请稍后重试。")))
            }
            let proxy =
                connection.remoteObjectProxyWithErrorHandler { [weak self] error in
                    self?.finish(
                        .failure(PowerServiceError(message: "无法读取硬件功率：\(error.localizedDescription)")))
                } as? PowerSamplingService
            guard let proxy else {
                finish(.failure(PowerServiceError(message: "功率服务接口不可用。")))
                return
            }
            proxy.sample { [weak self] data, error in
                guard let data, error == nil else {
                    self?.finish(.failure(PowerServiceError(message: error ?? "功率服务未返回数据。")))
                    return
                }
                self?.finish(.success(data))
            }
        }
    }

    func finish(_ next: Result<Data, Error>) {
        lock.lock()
        guard result == nil else {
            lock.unlock()
            return
        }
        result = next
        let callback = continuation
        continuation = nil
        lock.unlock()
        connection.invalidate()
        callback?.resume(with: next)
    }
}
