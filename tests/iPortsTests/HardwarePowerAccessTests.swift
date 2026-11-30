import Foundation
import PowerSupport
import ServiceManagement
import XCTest

@testable import iPorts

@MainActor
private final class TestPowerService: PowerServiceManaging {
    var status: SMAppService.Status = .notRegistered
    var registrations = 0
    var removals = 0
    var settingsOpened = 0
    var registrationError: Error?
    var transientFailures = 0
    func register() throws {
        registrations += 1
        if transientFailures > 0 {
            transientFailures -= 1
            throw NSError(domain: "SMAppServiceErrorDomain", code: 1)
        }
        if let registrationError { throw registrationError }
        status = .requiresApproval
    }
    func unregister() async throws {
        removals += 1
        status = .notRegistered
    }
    func openSettings() { settingsOpened += 1 }
}

private actor TestPowerSampler {
    var calls = 0
    var pending: CheckedContinuation<HardwarePowerReading, Error>?
    func read() async throws -> HardwarePowerReading {
        calls += 1
        return try await withCheckedThrowingContinuation { pending = $0 }
    }
    func finish() {
        pending?.resume(returning: HardwarePowerReading(watts: [.cpu: 2]))
        pending = nil
    }
}

final class HardwarePowerAccessTests: XCTestCase {
    @MainActor
    func testOpeningPanelNeverRegistersOrRequestsPermissionAutomatically() async throws {
        let service = TestPowerService()
        let domain = "local.iports.power-tests.\(UUID().uuidString)"
        let preferences = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { preferences.removePersistentDomain(forName: domain) }
        let access = HardwarePowerAccess(preferences: preferences, service: service)
        access.setVisible(true)
        try await Task.sleep(for: .milliseconds(30))
        access.setVisible(false)
        XCTAssertEqual(service.registrations, 0)
        XCTAssertEqual(service.settingsOpened, 0)
        XCTAssertEqual(access.state, .disabled)
        XCTAssertNil(access.reading)
    }

    @MainActor
    func testExplicitEnableRequestsSystemApprovalAndDisableUnregisters() async throws {
        let service = TestPowerService()
        let domain = "local.iports.power-tests.\(UUID().uuidString)"
        let preferences = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { preferences.removePersistentDomain(forName: domain) }
        let access = HardwarePowerAccess(preferences: preferences, service: service, isInstalled: { true })
        await access.enable()
        XCTAssertEqual(service.registrations, 1)
        XCTAssertEqual(service.settingsOpened, 1)
        XCTAssertEqual(access.state, .needsApproval)
        XCTAssertTrue(preferences.bool(forKey: "hardware-power.enabled"))
        service.status = .enabled
        access.refreshState()
        XCTAssertEqual(access.state, .ready)
        await access.disable()
        XCTAssertEqual(service.removals, 1)
        XCTAssertEqual(access.state, .disabled)
        XCTAssertFalse(preferences.bool(forKey: "hardware-power.enabled"))
    }

    @MainActor
    func testFailedRegistrationDoesNotSavePermission() async throws {
        let service = TestPowerService()
        service.registrationError = CocoaError(.fileReadNoPermission)
        let domain = "local.iports.power-tests.\(UUID().uuidString)"
        let preferences = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { preferences.removePersistentDomain(forName: domain) }
        let access = HardwarePowerAccess(preferences: preferences, service: service, isInstalled: { true })
        await access.enable()
        XCTAssertEqual(access.state, .unavailable)
        XCTAssertFalse(preferences.bool(forKey: "hardware-power.enabled"))
        XCTAssertEqual(service.settingsOpened, 0)
    }

    @MainActor
    func testMissingRegistrationCanBeRegisteredOnFirstEnable() async throws {
        let service = TestPowerService()
        service.status = .notFound
        let domain = "local.iports.power-tests.\(UUID().uuidString)"
        let preferences = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { preferences.removePersistentDomain(forName: domain) }
        let access = HardwarePowerAccess(preferences: preferences, service: service, isInstalled: { true })
        await access.enable()
        XCTAssertEqual(service.registrations, 1)
        XCTAssertEqual(access.state, .needsApproval)
    }

    @MainActor
    func testTransientRegistrationFailureIsRetriedAndUpdatedHelperRequiresExplicitAction() async throws {
        let service = TestPowerService()
        service.transientFailures = 1
        let domain = "local.iports.power-tests.\(UUID().uuidString)"
        let preferences = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { preferences.removePersistentDomain(forName: domain) }
        let access = HardwarePowerAccess(
            preferences: preferences, service: service, isInstalled: { true },
            helperRequirement: "version-one", registrationRetryDelay: .milliseconds(1))
        await access.enable()
        XCTAssertEqual(service.registrations, 2)
        service.status = .enabled
        let updated = HardwarePowerAccess(
            preferences: preferences, service: service, isInstalled: { true },
            helperRequirement: "version-two", registrationRetryDelay: .milliseconds(1))
        updated.refreshState()
        XCTAssertEqual(updated.state, .needsUpdate)
        XCTAssertEqual(service.registrations, 2)
        await updated.enable()
        XCTAssertEqual(service.removals, 1)
        XCTAssertEqual(service.registrations, 3)
        XCTAssertEqual(preferences.string(forKey: "hardware-power.helper-requirement"), "version-two")
    }

    @MainActor
    func testClosingPanelIgnoresLatePrivilegedSampleAndRevocationStopsSampling() async throws {
        let service = TestPowerService()
        service.status = .enabled
        let sampler = TestPowerSampler()
        let domain = "local.iports.power-tests.\(UUID().uuidString)"
        let preferences = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { preferences.removePersistentDomain(forName: domain) }
        preferences.set(true, forKey: "hardware-power.enabled")
        let access = HardwarePowerAccess(
            preferences: preferences, service: service, sample: { try await sampler.read() })
        access.setVisible(true)
        for _ in 0..<100 {
            if await sampler.calls > 0 { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        let calls = await sampler.calls
        XCTAssertEqual(calls, 1)
        access.setVisible(false)
        await sampler.finish()
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertNil(access.reading)
        service.status = .requiresApproval
        access.setVisible(true)
        try await Task.sleep(for: .milliseconds(30))
        access.setVisible(false)
        let revokedCalls = await sampler.calls
        XCTAssertEqual(revokedCalls, 1)
        XCTAssertEqual(access.state, .needsApproval)
    }

    func testRequestCancellationBeforeStartCompletesWithoutConnecting() async {
        let request = PowerSampleRequest(connection: NSXPCConnection(machServiceName: "local.iports.test"))
        request.finish(.failure(CancellationError()))
        do {
            _ = try await request.read()
            XCTFail("Cancelled request must throw")
        } catch is CancellationError {
        } catch { XCTFail("Unexpected error: \(error)") }
    }
}
