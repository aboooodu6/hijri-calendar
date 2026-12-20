// Hijri calendar app
import SwiftUI
import UserNotifications
import PhotosUI
import UIKit

// MARK: - Model

struct Appointment: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var date: Date
    var reminderDaysBefore: Int
    var notes: String = ""
    var photoData: Data? = nil
    var category: String = "موعد"

    enum CodingKeys: String, CodingKey {
        case id, title, date, reminderDaysBefore, notes, photoData, category
    }

    init(id: UUID = UUID(), title: String, date: Date, reminderDaysBefore: Int,
         notes: String = "", photoData: Data? = nil, category: String = "موعد") {
        self.id = id
        self.title = title
        self.date = date
        self.reminderDaysBefore = reminderDaysBefore
        self.notes = notes
        self.photoData = photoData
        self.category = category
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        date = try container.decode(Date.self, forKey: .date)
        reminderDaysBefore = try container.decode(Int.self, forKey: .reminderDaysBefore)
        notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        photoData = try container.decodeIfPresent(Data.self, forKey: .photoData)
        category = try container.decodeIfPresent(String.self, forKey: .category) ?? "موعد"
    }
}

enum AppointmentCategory {
    static let all: [(name: String, icon: String, color: Color)] = [
        ("موعد", "pin.fill", .purple),
        ("ملاحظة", "note.text", .orange),
        ("مستشفى", "cross.case.fill", .red),
        ("اجتماع", "person.2.fill", .blue),
        ("اتصال", "phone.fill", .green),
        ("مهم", "exclamationmark.triangle.fill", .orange)
    ]

    static func icon(for name: String) -> String {
        all.first { $0.name == name }?.icon ?? "pin.fill"
    }

    static func color(for name: String) -> Color {
        all.first { $0.name == name }?.color ?? .purple
    }
}

struct CategoryPicker: View {
    @Binding var selected: String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(AppointmentCategory.all, id: \.name) { item in
                    Button {
                        selected = item.name
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: item.icon)
                                .font(.title2)
                                .foregroundStyle(item.color)
                                .frame(width: 56, height: 56)
                                .background(item.color.opacity(0.12), in: Circle())
                                .overlay(
                                    Circle().stroke(
                                        selected == item.name ? item.color : .clear,
                                        lineWidth: 3
                                    )
                                )
                            Text(item.name)
                                .font(.caption)
                                .foregroundStyle(.primary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
        }
    }
}

@MainActor
final class AppointmentStore: ObservableObject {
    @Published var appointments: [Appointment] = [] {
        didSet { save() }
    }

    private let key = "appointments.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([Appointment].self, from: data) {
            appointments = decoded.sorted { $0.date < $1.date }
        } else {
            appointments = Self.seed.sorted { $0.date < $1.date }
        }
    }

    private static var seed: [Appointment] {
        func riyadhDate(year: Int, month: Int, day: Int, hour: Int, minute: Int) -> Date {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "Asia/Riyadh") ?? .current
            var components = DateComponents()
            components.year = year
            components.month = month
            components.day = day
            components.hour = hour
            components.minute = minute
            return calendar.date(from: components) ?? Date()
        }
        return [
            Appointment(
                title: "عيادة السكري - فرز",
                date: riyadhDate(year: 2026, month: 12, day: 27, hour: 13, minute: 20),
                reminderDaysBefore: 6,
                notes: "عيادة افتراضية",
                category: "مستشفى"
            ),
            Appointment(
                title: "إبراهيم - طب وجراحة العيون",
                date: riyadhDate(year: 2027, month: 2, day: 1, hour: 8, minute: 30),
                reminderDaysBefore: 1,
                notes: "عيادة افتراضية",
                category: "مستشفى"
            )
        ]
    }

    func add(_ appointment: Appointment) {
        appointments.append(appointment)
        appointments.sort { $0.date < $1.date }
        scheduleNotification(for: appointment)
    }

    func update(_ appointment: Appointment) {
        guard let index = appointments.firstIndex(where: { $0.id == appointment.id }) else { return }
        appointments[index] = appointment
        appointments.sort { $0.date < $1.date }
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: notificationIDs(for: appointment)
        )
        scheduleNotification(for: appointment)
    }

    func delete(at offsets: IndexSet) {
        let removed = offsets.map { appointments[$0] }
        appointments.remove(atOffsets: offsets)
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: removed.flatMap { notificationIDs(for: $0) }
        )
    }

    private func save() {
        if let data = try? JSONEncoder().encode(appointments) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func notificationIDs(for appointment: Appointment) -> [String] {
        ["", "-hour", "-now"].map { appointment.id.uuidString + $0 }
    }

    private func scheduleNotification(for appointment: Appointment) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else { return }
            let calendar = Calendar.current
            let earlyDate = calendar.date(
                byAdding: .day, value: -appointment.reminderDaysBefore, to: appointment.date
            ) ?? appointment.date
            let alarms: [(String, Date, String)] = [
                ("", earlyDate, appointment.reminderDaysBefore == 0
                    ? appointment.title
                    : "\(appointment.title) بعد \(appointment.reminderDaysBefore) يوم"),
                ("-hour", calendar.date(byAdding: .hour, value: -1, to: appointment.date) ?? appointment.date,
                 "\(appointment.title) بعد ساعة"),
                ("-now", appointment.date, "حان وقت \(appointment.title)")
            ]
            for (suffix, fireDate, body) in alarms where fireDate > Date() {
                let content = UNMutableNotificationContent()
                content.title = "⏰ منبه موعد"
                content.body = body
                content.sound = .default
                let components = calendar.dateComponents(
                    [.year, .month, .day, .hour, .minute], from: fireDate
                )
                let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
                let request = UNNotificationRequest(
                    identifier: appointment.id.uuidString + suffix,
                    content: content, trigger: trigger
                )
                center.add(request)
            }
        }
    }

    func rescheduleAll() {
        for appointment in appointments {
            UNUserNotificationCenter.current().removePendingNotificationRequests(
                withIdentifiers: notificationIDs(for: appointment)
            )
            scheduleNotification(for: appointment)
        }
    }

}

// MARK: - Formatting helpers

enum DateFormatting {
    static var hijriCalendar: Calendar {
        var calendar = Calendar(identifier: .islamicUmmAlQura)
        calendar.locale = Locale(identifier: "ar_SA")
        calendar.firstWeekday = 1
        return calendar
    }

    static func hijri(_ date: Date, style: DateFormatter.Style = .full) -> String {
        let calendar = hijriCalendar
        let monthNumber = calendar.component(.month, from: date)
        func part(_ format: String) -> String {
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.locale = Locale(identifier: "ar_SA")
            formatter.dateFormat = format
            return formatter.string(from: date)
        }
        if style == .full {
            return "\(part("EEEE")) \(part("d")) \(part("MMMM")) (\(monthNumber)) \(part("yyyy")) هـ"
        }
        return "\(part("d")) \(part("MMMM")) (\(monthNumber)) \(part("yyyy")) هـ"
    }

    static func gregorian(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "ar_SA")
        formatter.dateStyle = .long
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    static func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ar_SA")
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    static func monthTitle(_ date: Date) -> String {
        let calendar = hijriCalendar
        let monthNumber = calendar.component(.month, from: date)
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "ar_SA")
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: date) + " (\(monthNumber)) هـ"
    }
}

// MARK: - Views

struct ContentView: View {
    @EnvironmentObject private var store: AppointmentStore
    var body: some View {
        TabView {
            AppointmentsView()
                .tabItem { Label("مواعيدي", systemImage: "bell") }
            CalendarView()
                .tabItem { Label("التقويم", systemImage: "calendar") }
            PrayerView()
                .tabItem { Label("الصلاة", systemImage: "moon.stars.fill") }
            ConverterView()
                .tabItem { Label("المحوّل", systemImage: "arrow.left.arrow.right") }
        }
        .tint(Color(red: 0.05, green: 0.45, blue: 0.35))
        .preferredColorScheme(.light)
        .onAppear { store.rescheduleAll() }
    }
}

struct CalendarView: View {
    @EnvironmentObject private var store: AppointmentStore
    @State private var displayedMonth = Date()
    @State private var selectedDate = Date()
    @State private var showingAdd = false

    private var calendar: Calendar { DateFormatting.hijriCalendar }

    private var daysInMonth: [Date] {
        guard let interval = calendar.dateInterval(of: .month, for: displayedMonth),
              let range = calendar.range(of: .day, in: .month, for: displayedMonth) else {
            return []
        }
        return range.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: interval.start) }
    }

    private var leadingBlanks: Int {
        guard let first = daysInMonth.first else { return 0 }
        return (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    CountdownCardsView()
                    todayCard
                    monthHeader
                    weekdayHeader
                    monthGrid
                    selectedDayCard
                }
                .padding()
            }
            .navigationTitle("التقويم الهجري")
            .sheet(isPresented: $showingAdd) {
                AddAppointmentView(initialDate: selectedDate)
            }
            .background(Color(red: 0.97, green: 0.96, blue: 0.92).ignoresSafeArea())
        }
    }

    private var todayCard: some View {
        VStack(spacing: 6) {
            Text("اليوم")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(DateFormatting.hijri(Date()))
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text(DateFormatting.gregorian(Date()))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(.white, in: RoundedRectangle(cornerRadius: 20))
        .shadow(color: .black.opacity(0.06), radius: 8, y: 3)
    }

    private var monthHeader: some View {
        HStack {
            Button {
                moveMonth(by: -1)
            } label: {
                Image(systemName: "chevron.right")
            }
            Spacer()
            Text(DateFormatting.monthTitle(displayedMonth))
                .font(.title3.bold())
            Spacer()
            Button {
                moveMonth(by: 1)
            } label: {
                Image(systemName: "chevron.left")
            }
        }
        .font(.title3)
    }

    private var weekdayHeader: some View {
        HStack {
            ForEach(["الأحد", "الاثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة", "السبت"], id: \.self) { day in
                Text(day)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var monthGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 10) {
            ForEach(0..<leadingBlanks, id: \.self) { _ in
                Color.clear.frame(height: 44)
            }
            ForEach(daysInMonth, id: \.self) { date in
                dayCell(date)
            }
        }
        .padding()
        .background(.white, in: RoundedRectangle(cornerRadius: 20))
        .shadow(color: .black.opacity(0.06), radius: 8, y: 3)
    }

    private func dayCell(_ date: Date) -> some View {
        let isToday = calendar.isDateInToday(date)
        let isSelected = calendar.isDate(date, inSameDayAs: selectedDate)
        let hasAppointment = store.appointments.contains { calendar.isDate($0.date, inSameDayAs: date) }

        return Button {
            selectedDate = date
            showingAdd = true
        } label: {
            VStack(spacing: 2) {
                Text("\(calendar.component(.day, from: date))")
                    .font(.body.weight(isToday || isSelected ? .bold : .regular))
                Circle()
                    .fill(hasAppointment ? Color.orange : Color.clear)
                    .frame(width: 6, height: 6)
            }
            .frame(width: 42, height: 44)
            .foregroundStyle(isSelected ? .white : .primary)
            .background(
                isSelected ? Color(red: 0.05, green: 0.45, blue: 0.35)
                    : (isToday ? Color(red: 0.05, green: 0.45, blue: 0.35).opacity(0.15) : Color.clear),
                in: RoundedRectangle(cornerRadius: 12)
            )
        }
        .buttonStyle(.plain)
    }

    private var selectedDayCard: some View {
        let dayAppointments = store.appointments.filter {
            calendar.isDate($0.date, inSameDayAs: selectedDate)
        }
        return VStack(alignment: .leading, spacing: 8) {
            Text(DateFormatting.hijri(selectedDate))
                .font(.headline)
            Text(DateFormatting.gregorian(selectedDate))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if dayAppointments.isEmpty {
                Text("لا توجد مواعيد في هذا اليوم.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(dayAppointments) { appointment in
                    Label("\(appointment.title) — \(DateFormatting.time(appointment.date))",
                          systemImage: AppointmentCategory.icon(for: appointment.category))
                        .font(.subheadline)
                }
            }
            Button {
                showingAdd = true
            } label: {
                Label("إضافة موعد أو ملاحظة في هذا اليوم", systemImage: "plus.circle.fill")
                    .font(.headline)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.white, in: RoundedRectangle(cornerRadius: 20))
        .shadow(color: .black.opacity(0.06), radius: 8, y: 3)
    }

    private func moveMonth(by value: Int) {
        if let next = calendar.date(byAdding: .month, value: value, to: displayedMonth) {
            displayedMonth = next
        }
    }
}

struct CountdownCardsView: View {
    @AppStorage("salary.day") private var salaryDay = 27

    private var ramadanDate: Date {
        let calendar = DateFormatting.hijriCalendar
        let now = Date()
        let components = calendar.dateComponents([.year, .month], from: now)
        var year = components.year ?? 1448
        if (components.month ?? 1) > 9 { year += 1 }
        var target = DateComponents()
        target.year = year
        target.month = 9
        target.day = 1
        return calendar.date(from: target) ?? now
    }

    private var salaryDate: Date {
        let calendar = Calendar(identifier: .gregorian)
        let now = Date()
        func dateIn(monthOffset: Int) -> Date {
            let base = calendar.date(byAdding: .month, value: monthOffset, to: now) ?? now
            var components = calendar.dateComponents([.year, .month], from: base)
            let daysInMonth = calendar.range(of: .day, in: .month, for: base)?.count ?? 30
            components.day = min(salaryDay, daysInMonth)
            return calendar.date(from: components) ?? now
        }
        let thisMonth = dateIn(monthOffset: 0)
        if calendar.startOfDay(for: thisMonth) >= calendar.startOfDay(for: now) {
            return thisMonth
        }
        return dateIn(monthOffset: 1)
    }

    private func daysUntil(_ date: Date) -> Int {
        Calendar.current.dateComponents(
            [.day],
            from: Calendar.current.startOfDay(for: Date()),
            to: Calendar.current.startOfDay(for: date)
        ).day ?? 0
    }

    var body: some View {
        HStack(spacing: 12) {
            card(
                icon: "moon.stars.fill",
                title: "باقي على رمضان",
                days: daysUntil(ramadanDate),
                subtitle: DateFormatting.hijri(ramadanDate, style: .medium),
                color: Color(red: 0.35, green: 0.20, blue: 0.65)
            )
            card(
                icon: "banknote.fill",
                title: "باقي على الراتب",
                days: daysUntil(salaryDate),
                subtitle: DateFormatting.gregorian(salaryDate),
                color: Color(red: 0.05, green: 0.45, blue: 0.35)
            )
        }
        Stepper("يوم الراتب: \(salaryDay) من الشهر الميلادي", value: $salaryDay, in: 1...31)
            .font(.subheadline)
    }

    private func card(icon: String, title: String, days: Int, subtitle: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(color)
            Text(title)
                .font(.subheadline.bold())
            Text(days == 0 ? "اليوم" : "\(days) يوم")
                .font(.title.bold())
                .foregroundStyle(color)
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct AppointmentsView: View {
    @EnvironmentObject private var store: AppointmentStore
    @State private var showingAdd = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    CountdownCardsView()
                }
                if store.appointments.isEmpty {
                    Text("ما عندك مواعيد بعد. اضغط + لإضافة أول موعد.")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.appointments) { appointment in
                    NavigationLink {
                        AppointmentDetailView(appointment: appointment)
                    } label: {
                    HStack(spacing: 12) {
                    if let photoData = appointment.photoData,
                       let uiImage = UIImage(data: photoData) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Image(systemName: AppointmentCategory.icon(for: appointment.category))
                                .foregroundStyle(AppointmentCategory.color(for: appointment.category))
                            Text(appointment.title)
                                .font(.headline)
                        }
                        Text(DateFormatting.hijri(appointment.date))
                            .font(.subheadline)
                        Text("\(DateFormatting.gregorian(appointment.date)) — \(DateFormatting.time(appointment.date))")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        if !appointment.notes.isEmpty {
                            Text(appointment.notes)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    VStack(spacing: 0) {
                        Text("\(abs(daysRemaining(for: appointment.date)))")
                            .font(.title2.bold())
                        Text(countdownLabel(for: appointment.date))
                            .font(.caption2)
                    }
                    .foregroundStyle(.white)
                    .frame(width: 58, height: 58)
                    .background(
                        daysRemaining(for: appointment.date) < 0 ? Color.gray
                            : Color(red: 0.05, green: 0.45, blue: 0.35),
                        in: RoundedRectangle(cornerRadius: 14)
                    )
                    }
                    .padding(.vertical, 4)
                    }
                }
                .onDelete { store.delete(at: $0) }
            }
            .navigationTitle("مواعيدي")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showingAdd = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingAdd) {
                AddAppointmentView()
            }
        }
    }

    private func daysRemaining(for date: Date) -> Int {
        Calendar.current.dateComponents(
            [.day],
            from: Calendar.current.startOfDay(for: Date()),
            to: Calendar.current.startOfDay(for: date)
        ).day ?? 0
    }

    private func countdownLabel(for date: Date) -> String {
        let days = daysRemaining(for: date)
        if days > 1 { return "يوم باقي" }
        if days == 1 { return "بكرة" }
        if days == 0 { return "اليوم" }
        return "يوم فات"
    }

}

struct AddAppointmentView: View {
    @EnvironmentObject private var store: AppointmentStore
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var date: Date
    @State private var category = "موعد"

    init(initialDate: Date = Date()) {
        let calendar = Calendar.current
        var components = calendar.dateComponents([.year, .month, .day], from: initialDate)
        let now = calendar.dateComponents([.hour, .minute], from: Date())
        components.hour = now.hour
        components.minute = now.minute
        _date = State(initialValue: calendar.date(from: components) ?? initialDate)
    }
    @State private var reminderDaysBefore = 1
    @State private var notes = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var photoData: Data?

    var body: some View {
        NavigationStack {
            Form {
                Section("صورة الموعد") {
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label(photoData == nil ? "إرفاق صورة الموعد" : "تغيير الصورة",
                              systemImage: "photo.badge.plus")
                    }
                    if let photoData, let uiImage = UIImage(data: photoData) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 220)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                Section("النوع") {
                    CategoryPicker(selected: $category)
                }
                Section("الموعد") {
                    TextField("أدخل الموعد", text: $title)
                    DatePicker("التاريخ والوقت", selection: $date)
                    Text(DateFormatting.hijri(date))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Section("التذكير") {
                    Stepper("قبل الموعد بـ \(reminderDaysBefore) يوم",
                            value: $reminderDaysBefore, in: 0...30)
                }
                Section("ملاحظات") {
                    TextField("ملاحظات (اختياري)", text: $notes)
                }
            }
            .navigationTitle("موعد جديد")
            .onChange(of: photoItem) { newItem in
                Task {
                    if let data = try? await newItem?.loadTransferable(type: Data.self) {
                        photoData = UIImage(data: data)?.jpegData(compressionQuality: 0.6) ?? data
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("إلغاء") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("تسجيل") {
                        store.add(Appointment(
                            title: title.trimmingCharacters(in: .whitespaces),
                            date: date,
                            reminderDaysBefore: reminderDaysBefore,
                            notes: notes,
                            photoData: photoData
                        ))
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}


struct AppointmentDetailView: View {
    @EnvironmentObject private var store: AppointmentStore
    @State var appointment: Appointment
    @State private var photoItem: PhotosPickerItem?

    var body: some View {
        Form {
            Section("صورة الموعد") {
                if let photoData = appointment.photoData,
                   let uiImage = UIImage(data: photoData) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                } else {
                    Text("ما فيه صورة مرفقة بعد.")
                        .foregroundStyle(.secondary)
                }
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Label(appointment.photoData == nil ? "إرفاق صورة الموعد" : "تغيير الصورة",
                          systemImage: "photo.badge.plus")
                }
            }
            Section("النوع") {
                CategoryPicker(selected: $appointment.category)
            }
            Section("الموعد") {
                TextField("اسم الموعد", text: $appointment.title)
                    .font(.headline)
                DatePicker("التاريخ والوقت", selection: $appointment.date)
                Text(DateFormatting.hijri(appointment.date))
                    .foregroundStyle(.secondary)
            }
            Section("التذكير") {
                Stepper("قبل الموعد بـ \(appointment.reminderDaysBefore) يوم",
                        value: $appointment.reminderDaysBefore, in: 0...30)
            }
            Section("ملاحظات") {
                TextField("ملاحظات (اختياري)", text: $appointment.notes)
            }
        }
        .navigationTitle("تفاصيل الموعد")
        .onChange(of: photoItem) { newItem in
            Task {
                if let data = try? await newItem?.loadTransferable(type: Data.self) {
                    appointment.photoData = UIImage(data: data)?.jpegData(compressionQuality: 0.6) ?? data
                    store.update(appointment)
                }
            }
        }
        .onDisappear { store.update(appointment) }
    }
}

struct ConverterView: View {
    @State private var date = Date()

    var body: some View {
        NavigationStack {
            Form {
                Section("اختر التاريخ الميلادي") {
                    DatePicker("التاريخ", selection: $date, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                }
                Section("المقابل الهجري") {
                    Text(DateFormatting.hijri(date))
                        .font(.title3.bold())
                    Text(DateFormatting.gregorian(date))
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("محوّل التاريخ")
        }
    }
}
