import Foundation

public struct BatterySample: Codable, Sendable, Equatable {
    public let timestamp: Date
    public let level: Double            // 0.0...1.0, or -1 if unknown
    public let state: BatteryChargeState
    public let lowPowerMode: Bool
    public let thermal: ThermalLevel

    public init(timestamp: Date, level: Double, state: BatteryChargeState,
                lowPowerMode: Bool, thermal: ThermalLevel) {
        self.timestamp = timestamp
        self.level = level
        self.state = state
        self.lowPowerMode = lowPowerMode
        self.thermal = thermal
    }

    /// On a refresh, keep the first reading of the day and elapsed minutes at
    /// full charge or high heat. Skip bursts of duplicate notifications.
    public func shouldRecord(after previous: BatterySample, calendar: Calendar = .current) -> Bool {
        state != previous.state || thermal != previous.thermal || lowPowerMode != previous.lowPowerMode ||
        isLevelKnown != previous.isLevelKnown || (isLevelKnown && level != previous.level) ||
        ((state == .full || thermal >= .serious) && isLevelKnown &&
         timestamp.timeIntervalSince(previous.timestamp) >= 60) ||
        !calendar.isDate(timestamp, inSameDayAs: previous.timestamp)
    }

    public var isLevelKnown: Bool { (0...1).contains(level) }
    public var percent: Int { isLevelKnown ? Int((level * 100).rounded()) : 0 }
}
