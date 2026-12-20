import SwiftUI
import WidgetKit

// MARK: - Timeline

struct HijriEntry: TimelineEntry {
    let date: Date
}

struct HijriProvider: TimelineProvider {
    func placeholder(in context: Context) -> HijriEntry {
        HijriEntry(date: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (HijriEntry) -> Void) {
        completion(HijriEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<HijriEntry>) -> Void) {
        let calendar = Calendar.current
        let now = Date()
        var entries: [HijriEntry] = [HijriEntry(date: now)]

        // Entry at midnight of each of the next 7 days, so the Hijri
        // date rolls over automatically without opening the app.
        let startOfToday = calendar.startOfDay(for: now)
        for offset in 1...7 {
            if let day = calendar.date(byAdding: .day, value: offset, to: startOfToday) {
                entries.append(HijriEntry(date: day))
            }
        }

        let reloadDate = entries.last?.date ?? now
        completion(Timeline(entries: entries, policy: .after(reloadDate)))
    }
}

// MARK: - Formatting

enum WidgetDateFormatting {
    static var hijriCalendar: Calendar {
        var calendar = Calendar(identifier: .islamicUmmAlQura)
        calendar.locale = Locale(identifier: "ar_SA")
        calendar.firstWeekday = 1
        return calendar
    }

    static func weekday(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ar_SA")
        formatter.dateFormat = "EEEE"
        return formatter.string(from: date)
    }

    static func hijriDay(_ date: Date) -> Int {
        hijriCalendar.component(.day, from: date)
    }

    static func hijriMonthYear(_ date: Date) -> String {
        let calendar = hijriCalendar
        let monthNumber = calendar.component(.month, from: date)
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "ar_SA")
        formatter.dateFormat = "MMMM yyyy"
        return "\(formatter.string(from: date)) (\(monthNumber)) هـ"
    }

    static func gregorian(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "ar_SA")
        formatter.dateFormat = "d MMMM yyyy"
        return "\(formatter.string(from: date)) م"
    }

    /// Days remaining until 1 Ramadan, or nil while Ramadan is ongoing.
    static func daysUntilRamadan(from date: Date) -> Int? {
        let calendar = hijriCalendar
        let components = calendar.dateComponents([.year, .month], from: date)
        let month = components.month ?? 1
        if month == 9 { return nil }
        var year = components.year ?? 1448
        if month > 9 { year += 1 }
        var target = DateComponents()
        target.year = year
        target.month = 9
        target.day = 1
        guard let ramadan = calendar.date(from: target) else { return nil }
        let days = Calendar.current.dateComponents(
            [.day],
            from: Calendar.current.startOfDay(for: date),
            to: Calendar.current.startOfDay(for: ramadan)
        ).day ?? 0
        return max(days, 0)
    }
}

// MARK: - View

struct HijriWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: HijriEntry

    private var backgroundGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color(red: 0.04, green: 0.42, blue: 0.38),
                Color(red: 0.16, green: 0.22, blue: 0.55)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var body: some View {
        Group {
            if family == .systemMedium {
                HStack(spacing: 14) {
                    dateBlock
                    Rectangle()
                        .fill(Color.white.opacity(0.35))
                        .frame(width: 1)
                        .padding(.vertical, 14)
                    ramadanBlock
                }
                .padding(14)
            } else {
                dateBlock
                    .padding(12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetBackground(backgroundGradient)
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.locale, Locale(identifier: "ar_SA"))
    }

    private var dateBlock: some View {
        VStack(spacing: 2) {
            Text(WidgetDateFormatting.weekday(entry.date))
                .font(.headline)
                .foregroundColor(.white.opacity(0.9))
            Text("\(WidgetDateFormatting.hijriDay(entry.date))")
                .font(.system(size: family == .systemMedium ? 54 : 58, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(WidgetDateFormatting.hijriMonthYear(entry.date))
                .font(.subheadline.bold())
                .foregroundColor(Color(red: 1.0, green: 0.85, blue: 0.45))
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(WidgetDateFormatting.gregorian(entry.date))
                .font(.caption)
                .foregroundColor(.white.opacity(0.8))
                .minimumScaleFactor(0.7)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
    }

    private var ramadanBlock: some View {
        VStack(spacing: 4) {
            Image(systemName: "moon.stars.fill")
                .font(.title2)
                .foregroundColor(Color(red: 1.0, green: 0.85, blue: 0.45))
            if let days = WidgetDateFormatting.daysUntilRamadan(from: entry.date) {
                Text("باقي على رمضان")
                    .font(.subheadline.bold())
                    .foregroundColor(.white)
                Text(days == 0 ? "اليوم" : "\(days) يوم")
                    .font(.title.bold())
                    .foregroundColor(.white)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
            } else {
                Text("رمضان مبارك")
                    .font(.title3.bold())
                    .foregroundColor(.white)
                Text("يوم \(WidgetDateFormatting.hijriDay(entry.date)) من رمضان")
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.85))
            }
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
    }
}

extension View {
    @ViewBuilder
    func widgetBackground(_ gradient: LinearGradient) -> some View {
        if #available(iOS 17.0, *) {
            containerBackground(for: .widget) { gradient }
        } else {
            background(gradient)
        }
    }
}

// MARK: - Widget

struct HijriDateWidget: Widget {
    let kind = "HijriDateWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: HijriProvider()) { entry in
            HijriWidgetView(entry: entry)
        }
        .configurationDisplayName("التاريخ الهجري")
        .description("يعرض تاريخ اليوم الهجري على الشاشة الرئيسية ويتحدث تلقائياً كل يوم.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct HijriWidgetBundle: WidgetBundle {
    var body: some Widget {
        HijriDateWidget()
    }
}

struct HijriWidgetView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            HijriWidgetView(entry: HijriEntry(date: Date()))
                .previewContext(WidgetPreviewContext(family: .systemSmall))
            HijriWidgetView(entry: HijriEntry(date: Date()))
                .previewContext(WidgetPreviewContext(family: .systemMedium))
        }
    }
}
