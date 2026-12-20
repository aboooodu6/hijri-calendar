import SwiftUI
import CoreLocation
import AVFoundation

// MARK: - Prayer time calculation (Umm Al-Qura: Fajr 18.5°, Isha = Maghrib + 90 min)

struct PrayerTime: Identifiable {
    let name: String
    let date: Date
    var id: String { name }
}

enum PrayerCalculator {
    private static func dtr(_ d: Double) -> Double { d * .pi / 180 }
    private static func rtd(_ r: Double) -> Double { r * 180 / .pi }
    private static func fix(_ a: Double, _ m: Double) -> Double { a - m * floor(a / m) }

    static func times(latitude: Double, longitude: Double, date: Date = Date()) -> [PrayerTime] {
        let calendar = Calendar(identifier: .gregorian)
        let startOfDay = calendar.startOfDay(for: date)
        let julian = date.timeIntervalSince1970 / 86400.0 + 2440587.5
        let d = julian - 2451545.0
        let g = fix(357.529 + 0.98560028 * d, 360)
        let q = fix(280.459 + 0.98564736 * d, 360)
        let l = fix(q + 1.915 * sin(dtr(g)) + 0.020 * sin(dtr(2 * g)), 360)
        let e = 23.439 - 0.00000036 * d
        let ra = rtd(atan2(cos(dtr(e)) * sin(dtr(l)), cos(dtr(l)))) / 15
        let declination = rtd(asin(sin(dtr(e)) * sin(dtr(l))))
        let equation = q / 15 - fix(ra, 24)
        let timeZone = Double(TimeZone.current.secondsFromGMT(for: date)) / 3600.0
        let dhuhr = 12 - equation + timeZone - longitude / 15

        func hourAngle(_ angle: Double) -> Double {
            let cosH = (-sin(dtr(angle)) - sin(dtr(declination)) * sin(dtr(latitude)))
                / (cos(dtr(declination)) * cos(dtr(latitude)))
            return rtd(acos(min(1, max(-1, cosH)))) / 15
        }
        let asrAngle = -rtd(atan(1 / (1 + tan(dtr(abs(latitude - declination))))))

        let fajr = dhuhr - hourAngle(18.5)
        let sunrise = dhuhr - hourAngle(0.833)
        let asr = dhuhr + hourAngle(asrAngle)
        let maghrib = dhuhr + hourAngle(0.833)
        let isha = maghrib + 1.5

        func make(_ name: String, _ hours: Double) -> PrayerTime {
            PrayerTime(name: name, date: startOfDay.addingTimeInterval(hours * 3600))
        }
        return [
            make("صلاة الفجر", fajr),
            make("الشروق", sunrise),
            make("صلاة الظهر", dhuhr),
            make("صلاة العصر", asr),
            make("صلاة المغرب", maghrib),
            make("صلاة العشاء", isha)
        ]
    }

    static func qiblaBearing(latitude: Double, longitude: Double) -> Double {
        let kaabaLat = 21.4225
        let kaabaLng = 39.8262
        let deltaLng = dtr(kaabaLng - longitude)
        let y = sin(deltaLng)
        let x = cos(dtr(latitude)) * tan(dtr(kaabaLat)) - sin(dtr(latitude)) * cos(deltaLng)
        return fix(rtd(atan2(y, x)), 360)
    }
}

// MARK: - Location

@MainActor
final class LocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var cityName: String
    @Published var latitude: Double
    @Published var longitude: Double
    @Published var heading: Double = 0
    @Published var statusMessage: String = ""

    private let manager = CLLocationManager()

    override init() {
        let defaults = UserDefaults.standard
        cityName = defaults.string(forKey: "prayer.city") ?? "حفر الباطن"
        latitude = defaults.object(forKey: "prayer.lat") as? Double ?? 28.4333
        longitude = defaults.object(forKey: "prayer.lng") as? Double ?? 45.9667
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func detectCity() {
        statusMessage = "جارٍ تحديد مدينتك…"
        manager.requestWhenInUseAuthorization()
        manager.requestLocation()
    }

    func startHeading() {
        manager.requestWhenInUseAuthorization()
        if CLLocationManager.headingAvailable() {
            manager.startUpdatingHeading()
        }
    }

    func stopHeading() {
        manager.stopUpdatingHeading()
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.first else { return }
        Task { @MainActor in
            latitude = location.coordinate.latitude
            longitude = location.coordinate.longitude
            let defaults = UserDefaults.standard
            defaults.set(latitude, forKey: "prayer.lat")
            defaults.set(longitude, forKey: "prayer.lng")
            let geocoder = CLGeocoder()
            if let placemarks = try? await geocoder.reverseGeocodeLocation(location),
               let name = placemarks.first?.locality ?? placemarks.first?.administrativeArea {
                cityName = name
                defaults.set(name, forKey: "prayer.city")
            }
            statusMessage = "تم تحديد مدينتك: \(cityName)"
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let value = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        Task { @MainActor in heading = value }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            statusMessage = "ما قدرت أحدد الموقع. تأكد أن خدمة الموقع مفعّلة واسمح للتطبيق."
        }
    }
}

// MARK: - Camera preview

struct CameraPreview: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        let session = AVCaptureSession()
        session.sessionPreset = .high
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return view }
        session.addInput(input)
        let previewLayer = AVCaptureVideoPreviewLayer(session: session)
        previewLayer.videoGravity = .resizeAspectFill
        previewLayer.frame = UIScreen.main.bounds
        view.layer.addSublayer(previewLayer)
        DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
        context.coordinator.session = session
        context.coordinator.previewLayer = previewLayer
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.previewLayer?.frame = uiView.bounds
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var session: AVCaptureSession?
        var previewLayer: AVCaptureVideoPreviewLayer?
        deinit { session?.stopRunning() }
    }
}

// MARK: - Prayer tab

struct PrayerView: View {
    @StateObject private var location = LocationManager()
    @State private var showingQibla = false
    @State private var now = Date()

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private let teal = Color(red: 0.05, green: 0.62, blue: 0.70)

    private var prayers: [PrayerTime] {
        PrayerCalculator.times(latitude: location.latitude, longitude: location.longitude, date: now)
    }

    private var nextPrayer: PrayerTime? {
        if let upcoming = prayers.first(where: { $0.date > now && $0.name != "الشروق" }) {
            return upcoming
        }
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: now) ?? now
        return PrayerCalculator.times(
            latitude: location.latitude, longitude: location.longitude, date: tomorrow
        ).first
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Button {
                        location.detectCity()
                    } label: {
                        HStack {
                            Image(systemName: "location.fill")
                            Text(location.cityName)
                                .font(.title3.bold())
                            Spacer()
                            Text("اضغط لتحديد مدينتك تلقائياً")
                                .font(.caption)
                        }
                        .foregroundStyle(.white)
                        .padding()
                        .background(teal, in: Capsule())
                    }

                    if !location.statusMessage.isEmpty {
                        Text(location.statusMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if let next = nextPrayer {
                        VStack(spacing: 4) {
                            Text("باقي على أذان \(next.name)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text(countdown(to: next.date))
                                .font(.system(size: 44, weight: .bold, design: .rounded))
                                .foregroundStyle(teal)
                                .monospacedDigit()
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.teal.opacity(0.08), in: RoundedRectangle(cornerRadius: 20))
                    }

                    VStack(spacing: 0) {
                        ForEach(prayers) { prayer in
                            HStack {
                                Text(prayer.name)
                                    .font(.title3)
                                Spacer()
                                Text(timeText(prayer.date))
                                    .font(.title3)
                                    .monospacedDigit()
                            }
                            .foregroundStyle(isNext(prayer) ? teal : .primary)
                            .fontWeight(isNext(prayer) ? .bold : .regular)
                            .padding(.vertical, 14)
                            if prayer.name != "صلاة العشاء" {
                                Divider()
                            }
                        }
                    }
                    .padding(.horizontal)
                    .background(.white, in: RoundedRectangle(cornerRadius: 20))
                    .shadow(color: .black.opacity(0.06), radius: 8, y: 3)

                    Button {
                        showingQibla = true
                    } label: {
                        Label("تحديد القبلة بالكاميرا", systemImage: "camera.fill")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color(red: 0.05, green: 0.45, blue: 0.35),
                                        in: RoundedRectangle(cornerRadius: 16))
                    }
                }
                .padding()
            }
            .background(Color(red: 0.97, green: 0.98, blue: 0.97))
            .navigationTitle("أوقات الصلاة")
            .sheet(isPresented: $showingQibla) {
                QiblaView(location: location)
            }
            .onReceive(timer) { now = $0 }
        }
    }

    private func isNext(_ prayer: PrayerTime) -> Bool {
        nextPrayer?.name == prayer.name && prayer.date > now
    }

    private func timeText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ar_SA")
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: date)
    }

    private func countdown(to date: Date) -> String {
        let seconds = max(0, Int(date.timeIntervalSince(now)))
        return String(format: "%d:%02d:%02d", seconds / 3600, (seconds % 3600) / 60, seconds % 60)
    }
}

// MARK: - Qibla with camera

struct QiblaView: View {
    @ObservedObject var location: LocationManager
    @Environment(\.dismiss) private var dismiss

    private var bearing: Double {
        PrayerCalculator.qiblaBearing(latitude: location.latitude, longitude: location.longitude)
    }

    private var relativeAngle: Double {
        bearing - location.heading
    }

    private var aligned: Bool {
        let normalized = (relativeAngle + 540).truncatingRemainder(dividingBy: 360) - 180
        return abs(normalized) < 8
    }

    var body: some View {
        ZStack {
            CameraPreview()
                .ignoresSafeArea()

            VStack {
                HStack {
                    Button("إغلاق") { dismiss() }
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.5), in: Capsule())
                    Spacer()
                }
                .padding()

                Spacer()

                Image(systemName: "location.north.fill")
                    .font(.system(size: 90))
                    .foregroundStyle(aligned ? .green : .yellow)
                    .shadow(radius: 6)
                    .rotationEffect(.degrees(relativeAngle))
                    .animation(.easeInOut(duration: 0.2), value: relativeAngle)

                Text(aligned ? "أنت باتجاه القبلة الآن 🕋" : "لف الجوال حتى يصير السهم فوق")
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(.black.opacity(0.55), in: Capsule())
                    .padding(.top, 16)

                Text("اتجاه القبلة من \(location.cityName): \(Int(bearing.rounded()))°")
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .padding(.top, 8)

                Spacer()
            }
        }
        .onAppear {
            AVCaptureDevice.requestAccess(for: .video) { _ in }
            location.startHeading()
        }
        .onDisappear { location.stopHeading() }
    }
}
