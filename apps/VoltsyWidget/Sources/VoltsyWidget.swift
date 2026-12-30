// apps/VoltsyWidget/Sources/VoltsyWidget.swift
import WidgetKit
import SwiftUI
import VoltsyCore
import VoltMascot

struct VoltEntry: TimelineEntry {
    let date: Date
    let state: VoltState?
}

struct VoltProvider: TimelineProvider {
    private var preview: VoltState { VoltState(mood: .content, bellyFill: 0.6, tint: .green) }
    func placeholder(in context: Context) -> VoltEntry { VoltEntry(date: Date(), state: preview) }
    func getSnapshot(in context: Context, completion: @escaping (VoltEntry) -> Void) {
        completion(VoltEntry(date: Date(), state: context.isPreview ? preview : VoltSnapshotStore.read()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<VoltEntry>) -> Void) {
        let entry = VoltEntry(date: Date(), state: VoltSnapshotStore.read())
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date()
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct VoltsyWidgetEntryView: View {
    var entry: VoltEntry
    var body: some View {
        Group {
            if let state = entry.state {
                VoltView(state: state, size: 96)
            } else {
                Label("Volt", systemImage: "questionmark.circle")
            }
        }
        .containerBackground(.background, for: .widget)
    }
}

struct VoltsyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "VoltsyWidget", provider: VoltProvider()) { entry in
            VoltsyWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Volt")
        .description(Text("Your battery buddy at a glance.", tableName: "Charging"))
        .supportedFamilies([.systemSmall])
    }
}

@main
struct VoltsyWidgetBundle: WidgetBundle {
    var body: some Widget {
        VoltsyWidget()
        VoltChargingLiveActivity()
    }
}
