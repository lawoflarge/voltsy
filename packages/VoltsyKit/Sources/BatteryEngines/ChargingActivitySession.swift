import VoltsyCore

/// One Live Activity per observed charging session. Disappearance after a successful
/// start may be a dismissal. Only retry a request that never succeeded.
public struct ChargingActivitySession {
    public enum Event {
        case reading([BatterySample])
        case foreground
    }

    public enum Action: Equatable {
        case none, end, request(eta: Int?), update(eta: Int?)
    }

    private enum Progress { case idle, pending, presented }
    private var progress = Progress.idle

    public init() {}

    public mutating func didStart() {
        progress = .presented
    }

    public mutating func action(for current: BatterySample, event: Event,
                                exists: Bool, enabled: Bool) -> Action {
        switch current.state {
        case .unplugged:
            progress = .idle
            return exists ? .end : .none
        case .unknown:
            // If we end an existing activity ourselves, allow a fresh start once
            // the reading recovers. A missing activity may already be dismissed.
            if exists { progress = .idle }
            return exists ? .end : .none
        case .charging, .full:
            break
        }

        if exists { progress = .presented }
        guard current.isLevelKnown else { return .none }
        if case .foreground = event {
            // An unchanged reading can recover a deferred start, but cannot
            // refresh an existing estimate or its stale date.
            guard current.state == .charging, progress == .pending, enabled else { return .none }
            return .request(eta: nil)
        }

        if !exists {
            guard current.state == .charging, progress != .presented else { return .none }
            progress = .pending
            guard enabled else { return .none }
        }
        let eta: Int?
        if current.state == .charging, case let .reading(samples) = event, samples.last == current {
            eta = ChargeEstimateEngine.minutesToLevel(current.level >= 0.8 ? 1 : 0.8, from: samples)
        } else {
            eta = nil
        }
        return exists ? .update(eta: eta) : .request(eta: eta)
    }
}
