import SwiftUI

@main
struct HijriCalendarApp: App {
    @StateObject private var store = AppointmentStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "ar_SA"))
        }
    }
}
