import Foundation
import PowerSupport

/// No client-supplied command, arguments, environment, or paths cross the root boundary.
private final class PowerSampler: @unchecked Sendable {
    static let shared = PowerSampler()
    private let lock = NSLock()
    private var active: (UUID, Process)?

    func cancel(_ owner: UUID) {
        lock.lock()
        defer { lock.unlock() }
        guard let active, active.0 == owner, active.1.isRunning else { return }
        active.1.terminate()
    }

    func sample(owner: UUID, reply: @escaping @Sendable (Data?, String?) -> Void) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/powermetrics")
        #if arch(arm64)
            let samplers = "cpu_power,gpu_power,ane_power"
        #else
            let samplers = "cpu_power,gpu_power"
        #endif
        process.arguments = ["--samplers", samplers, "--sample-rate", "1000", "--sample-count", "1"]
        process.environment = ["LC_ALL": "C", "LANG": "C", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        lock.lock()
        guard active == nil else {
            lock.unlock()
            reply(nil, "硬件功率正在采样，请稍后重试。")
            return
        }
        active = (owner, process)
        do { try process.run() } catch {
            active = nil
            lock.unlock()
            reply(nil, "无法启动系统功率采样：\(error.localizedDescription)")
            return
        }
        lock.unlock()
        DispatchQueue.global().async {
            let timeout = DispatchWorkItem {
                if process.isRunning { process.terminate() }
            }
            let kill = DispatchWorkItem {
                if process.isRunning { Darwin.kill(process.processIdentifier, SIGKILL) }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: timeout)
            DispatchQueue.global().asyncAfter(deadline: .now() + 6, execute: kill)
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            timeout.cancel()
            kill.cancel()
            self.lock.lock()
            self.active = nil
            self.lock.unlock()
            guard process.terminationReason == .exit, process.terminationStatus == 0 else {
                reply(nil, "系统功率采样失败或超时；此机型可能不支持所选指标。")
                return
            }
            reply(data, nil)
        }
    }
}

private final class PowerConnection: NSObject, PowerSamplingService, @unchecked Sendable {
    let id = UUID()

    func sample(withReply reply: @escaping (Data?, String?) -> Void) {
        // NSXPC invokes this reply on its own queue; the wrapper transfers it to
        // the bounded sampling worker without exposing the connection elsewhere.
        let callback = PowerReply(reply)
        PowerSampler.shared.sample(owner: id) { callback.send($0, $1) }
    }
}

private final class PowerReply: @unchecked Sendable {
    let block: (Data?, String?) -> Void
    init(_ block: @escaping (Data?, String?) -> Void) { self.block = block }
    func send(_ data: Data?, _ error: String?) { block(data, error) }
}

private final class PowerListener: NSObject, NSXPCListenerDelegate {
    let appExecutable: URL

    init(appExecutable: URL) { self.appExecutable = appExecutable }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        // The host application can update while the idle service is still alive.
        // Validate the currently installed host instead of retaining its old hash.
        guard let clientRequirement = try? PowerServiceIdentity.requirement(for: appExecutable) else {
            return false
        }
        connection.setCodeSigningRequirement(clientRequirement)
        connection.exportedInterface = NSXPCInterface(with: PowerSamplingService.self)
        let service = PowerConnection()
        connection.exportedObject = service
        connection.invalidationHandler = { PowerSampler.shared.cancel(service.id) }
        connection.interruptionHandler = { PowerSampler.shared.cancel(service.id) }
        connection.resume()
        return true
    }
}

@main
enum PowerHelper {
    static func main() throws {
        let executable = try PowerServiceIdentity.executableURL()
        let appExecutable = executable.deletingLastPathComponent().appendingPathComponent("iPorts")
        let delegate = PowerListener(appExecutable: appExecutable)
        let listener = NSXPCListener(machServiceName: PowerServiceIdentity.name)
        listener.delegate = delegate
        listener.resume()
        withExtendedLifetime(delegate) { RunLoop.current.run() }
    }
}
