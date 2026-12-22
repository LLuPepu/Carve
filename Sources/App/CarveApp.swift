import SwiftUI

enum AppTab: Hashable { case map, coach, record, snow, profile }

@main
struct CarveApp: App {
    @StateObject private var recorder = Recorder()
    @StateObject private var lifts = LiftStore()
    @StateObject private var here = Here()
    @State private var tab = AppTab.map

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                Tab("Mappa", systemImage: "map.fill", value: AppTab.map) { SkiMapView() }
                Tab("Coach", systemImage: "figure.skiing.downhill", value: AppTab.coach) {
                    CoachView(store: recorder.store) { tab = .record }
                }
                Tab("Registra", systemImage: "record.circle.fill", value: AppTab.record) {
                    RecordView(recorder: recorder, sensor: recorder.boot, store: recorder.store)
                }
                Tab("Neve", systemImage: "snowflake", value: AppTab.snow) { SnowView() }
                Tab("Profilo", systemImage: "person.crop.circle.fill", value: AppTab.profile) {
                    ProfileView(store: recorder.store) { tab = .record }
                }
            }
            .tabBarMinimizeBehavior(.onScrollDown)
            .tint(Theme.coral)
            .environmentObject(lifts)
            .environmentObject(here)
            .task { await lifts.load() }
        }
    }
}

enum Fmt {
    private static let it = Locale(identifier: "it_IT")
    static func kmh(_ ms: Double) -> String { m(ms * 3.6) }
    static func km(_ m: Double) -> String { String(format: "%.1f", locale: it, m / 1000) }
    static func m(_ m: Double) -> String { Int(m.rounded()).formatted(.number.locale(it)) }
    static func deg(_ d: Double?) -> String { d.map { m($0) + "°" } ?? "–" }
    static func time(_ s: Double) -> String {
        let n = Int(s), h = n / 3600, m = n / 60 % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, n % 60) : String(format: "%d:%02d", m, n % 60)
    }
}
