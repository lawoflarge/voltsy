// apps/Voltsy/Sources/LiveActivity/ChargingActivityController.swift
// Drive the charging Live Activity locally. Read existing IDs from ActivityKit
// so a relaunched app can adopt the current banner.
#if canImport(ActivityKit)
import Foundation
import ActivityKit
import VoltsyCore
import BatteryEngines

@MainActor
final class ChargingActivityController {
    private static let staleAfter: TimeInterval = 60 * 60
    private var session = ChargingActivitySession()
    private var ending: Set<String> = []
    private var latestUpdate: Task<Void, Never>?

    func sync(current: BatterySample, event: ChargingActivitySession.Event, voltState: VoltState?) {
        let ids = Activity<VoltActivityAttributes>.activities.map(\.id).filter { !ending.contains($0) }
        let action = session.action(for: current, event: event, exists: !ids.isEmpty,
                                    enabled: ActivityAuthorizationInfo().areActivitiesEnabled)
        switch action {
        case .none:
            return
        case .end:
            end(ids)
        case .request(let eta), .update(let eta):
            guard let voltState else { return }
            let full = current.state == .full
            let content = VoltActivityAttributes.ContentState(
                voltState: voltState, percent: current.percent, etaMinutes: eta,
                targetIsFull: full || current.level >= 0.8, isComplete: full)
            let staleDate = Date().addingTimeInterval(Self.staleAfter)
            if let id = ids.first {
                // Send readings in observation order, even after a clock change.
                let previous = latestUpdate
                latestUpdate = Task {
                    await previous?.value
                    guard !ending.contains(id) else { return }
                    for activity in Activity<VoltActivityAttributes>.activities where activity.id == id {
                        await activity.update(ActivityContent(state: content, staleDate: staleDate))
                    }
                }
            } else {
                do {
                    _ = try Activity<VoltActivityAttributes>.request(
                        attributes: VoltActivityAttributes(),
                        content: ActivityContent(state: content, staleDate: staleDate))
                    session.didStart()
                } catch {
                    // A request before the first active scene can fail. Leave it pending.
                }
            }
        }
    }

    private func end(_ ids: [String]) {
        // A quick reconnect can start a different activity before this task runs.
        ending.formUnion(ids)
        Task {
            defer { ending.subtract(ids) }
            for activity in Activity<VoltActivityAttributes>.activities where ids.contains(activity.id) {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}
#endif
