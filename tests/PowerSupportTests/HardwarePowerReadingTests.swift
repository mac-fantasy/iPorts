import Foundation
import PowerSupport
import XCTest

final class HardwarePowerReadingTests: XCTestCase {
    func testParsesNamedRailsWithExplicitUnitsAndPreservesReportedZero() {
        let text = """
            CPU Power: 2149 mW
            GPU Power: 0 mW
            ANE Power: 3.25 W
            DRAM Power: 520 mW
            Combined Power (CPU + GPU + ANE): 9000 mW
            Package Power: 12000 mW
            """
        let reading = HardwarePowerReading.parse(Data(text.utf8))
        XCTAssertEqual(reading.watts, [.cpu: 2.149, .gpu: 0, .ane: 3.25, .memory: 0.52])
    }

    func testRejectsMalformedMissingNegativeAndOutOfRangeValues() {
        for text in [
            "CPU Power: -1 mW", "GPU Power: nan W", "CPU Power: 10 kW",
            "CPU Power: 10001 W", "CPU Power: 10", "CPU Power: 10 W trailing",
            "CPU Power: true W", "CPU active residency: 99%", "Combined Power: 12000 mW", "",
        ] {
            XCTAssertTrue(HardwarePowerReading.parse(Data(text.utf8)).watts.isEmpty, text)
        }
    }

    func testDoesNotMergeMultipleSamplesOrPackagesIntoOneRail() {
        let text = "CPU Power: 1000 mW\nGPU Power: 500 mW\nCPU Power: 2000 mW\n"
        XCTAssertEqual(HardwarePowerReading.parse(Data(text.utf8)).watts, [.gpu: 0.5])
    }

    func testIdenticalRailRepeatedByTwoSamplersIsShownOnce() {
        let text = "GPU Power: 25 mW\nCPU Power: 3000 mW\nGPU Power: 0.025 W\n"
        XCTAssertEqual(HardwarePowerReading.parse(Data(text.utf8)).watts, [.cpu: 3, .gpu: 0.025])
    }

    func testDedicatedGPUSamplerTakesPriorityOverProcessorSectionEstimate() {
        let text = """
            *** Sampled system activity (1 second elapsed) ***
            **** Processor usage ****
            CPU Power: 2344 mW
            GPU Power: 539 mW
            ANE Power: 0 mW
            Combined Power (CPU + GPU + ANE): 2883 mW
            **** GPU usage ****
            GPU Power: 550 mW
            """
        XCTAssertEqual(
            HardwarePowerReading.parse(Data(text.utf8)).watts, [.cpu: 2.344, .gpu: 0.55, .ane: 0])
        XCTAssertTrue(HardwarePowerReading.parse(Data((text + "\n" + text).utf8)).watts.isEmpty)
    }

    func testValidatesConstructedReadingsAndRoundTrips() throws {
        let reading = HardwarePowerReading(watts: [.cpu: .infinity, .gpu: -2, .ane: 0, .memory: 20_000])
        XCTAssertEqual(reading.watts, [.ane: 0])
        let decoded = try JSONDecoder().decode(HardwarePowerReading.self, from: JSONEncoder().encode(reading))
        XCTAssertEqual(decoded.watts, reading.watts)
        XCTAssertEqual(decoded.sampledAt, reading.sampledAt)
    }

    func testCodeRequirementRejectsUnsignedExecutables() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("not a signed executable".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertThrowsError(try PowerServiceIdentity.requirement(for: url))
        XCTAssertFalse(try PowerServiceIdentity.requirement(for: URL(fileURLWithPath: "/bin/echo")).isEmpty)
    }

    func testExecutablePathComesFromLoadedImageAndExistsIndependentlyOfLaunchArguments() throws {
        let executable = try PowerServiceIdentity.executableURL()
        XCTAssertTrue(executable.path.hasPrefix("/"))
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: executable.path))
    }
}
