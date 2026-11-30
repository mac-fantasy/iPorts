import CoreFoundation
import Foundation

public enum PowerComponent: String, Codable, CaseIterable, Sendable {
    case cpu, gpu, ane, memory
}

public struct HardwarePowerReading: Codable, Sendable {
    public let watts: [PowerComponent: Double]
    public let sampledAt: Date

    public init(watts: [PowerComponent: Double], sampledAt: Date = Date()) {
        self.watts = watts.filter { $0.value.isFinite && $0.value >= 0 && $0.value <= 10_000 }
        self.sampledAt = sampledAt
    }

    /// Parse only explicitly named rails with explicit units. Package/combined power
    /// overlaps the individual rails and must never be added to them.
    public static func parse(_ data: Data, sampledAt: Date = Date()) -> HardwarePowerReading {
        let expression = try! NSRegularExpression(
            pattern: #"^\s*(CPU|GPU|ANE|DRAM) Power:\s*([0-9]+(?:\.[0-9]+)?)\s*(mW|W)\s*$"#,
            options: [.anchorsMatchLines])
        let text = String(decoding: data, as: UTF8.self)
        let names: [String: PowerComponent] = ["CPU": .cpu, "GPU": .gpu, "ANE": .ane, "DRAM": .memory]
        var readings: [PowerComponent: Double] = [:]
        var duplicated = Set<PowerComponent>()
        for match in expression.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            let parts = (1...3).compactMap { Range(match.range(at: $0), in: text).map { String(text[$0]) } }
            guard parts.count == 3, let component = names[parts[0]], let amount = Double(parts[1]) else {
                continue
            }
            let watts = parts[2] == "mW" ? amount / 1_000 : amount
            guard watts.isFinite, watts <= 10_000 else { continue }
            // Some OS versions repeat the same GPU rail in the CPU and GPU
            // sampler sections. Conflicting values are ambiguous; identical
            // values describe the same rail and must be counted only once.
            if let previous = readings[component], previous != watts { duplicated.insert(component) }
            readings[component] = watts
        }
        for component in duplicated { readings.removeValue(forKey: component) }
        return HardwarePowerReading(watts: readings, sampledAt: sampledAt)
    }
}
