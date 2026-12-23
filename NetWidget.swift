import WidgetKit
import SwiftUI

// MARK: - Timeline

struct NetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct NetProvider: TimelineProvider {
    func placeholder(in context: Context) -> NetEntry {
        NetEntry(date: .now, snapshot: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (NetEntry) -> Void) {
        completion(NetEntry(date: .now, snapshot: context.isPreview ? .sample : WidgetSnapshot.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NetEntry>) -> Void) {
        let now = Date.now
        let entry = NetEntry(date: now, snapshot: WidgetSnapshot.load())
        // The app pushes updates whenever a payment is logged. Also redraw at the start of next month
        // (to reset to zero), and every few hours just in case.
        let nextMonth = Calendar.current.dateInterval(of: .month, for: now)?.end ?? now.addingTimeInterval(6 * 3600)
        let refresh = min(nextMonth, now.addingTimeInterval(6 * 3600))
        completion(Timeline(entries: [entry], policy: .after(refresh)))
    }
}

// MARK: - The square: In − Out = Net

struct NetWidgetView: View {
    let entry: NetEntry

    var body: some View {
        let totals = entry.snapshot?.totals(for: entry.date) ?? (received: 0, spent: 0)
        let net = totals.received - totals.spent

        VStack(alignment: .leading, spacing: 0) {
            Text(entry.date.formatted(.dateTime.month(.wide)).uppercased())
                .font(.system(size: 11, weight: .semibold))
                .kerning(0.8)
                .foregroundStyle(.secondary)

            Spacer(minLength: 6)

            if entry.snapshot == nil {
                Text(WidgetSnapshot.workingGroup == nil
                     ? "Can't reach SpendTrack's data. See Settings → Widget in the app."
                     : "Open SpendTrack once to show this month's numbers.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else {
                line(label: "In", sign: "", value: totals.received)
                line(label: "Out", sign: "−", value: totals.spent)
                    .padding(.top, 3)

                Rectangle()
                    .fill(.primary)
                    .frame(height: 1.5)
                    .padding(.vertical, 6)

                HStack(alignment: .firstTextBaseline) {
                    Text("Net")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Text((net < 0 ? "−" : "") + WidgetSnapshot.rupees(abs(net)))
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                }
            }
        }
        .containerBackground(for: .widget) { Color(.systemBackground) }
    }

    private func line(label: String, sign: String, value: Double) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(sign.isEmpty ? WidgetSnapshot.rupees(value) : "\(sign) \(WidgetSnapshot.rupees(value))")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
        }
    }
}

// MARK: - Widget

struct NetWidget: Widget {
    let kind = "NetWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: NetProvider()) { entry in
            NetWidgetView(entry: entry)
        }
        .configurationDisplayName("Net this month")
        .description("Money received minus money spent this month.")
        .supportedFamilies([.systemSmall])
    }
}

@main
struct SpendTrackWidgetBundle: WidgetBundle {
    var body: some Widget {
        NetWidget()
    }
}
