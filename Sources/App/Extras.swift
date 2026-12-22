import CoreLocation
import SwiftUI

/// Posizione attuale, per mappa e SOS. Attiva solo mentre serve.
final class Here: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var location: CLLocation?
    @Published private(set) var denied = false
    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }
    func start() {
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        manager.startUpdatingLocation()
    }
    func stop() { manager.stopUpdatingLocation() }
    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        denied = m.authorizationStatus == .denied || m.authorizationStatus == .restricted
    }
    func locationManager(_ m: CLLocationManager, didUpdateLocations l: [CLLocation]) { location = l.last }
    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {}
}

struct SOSView: View {
    @EnvironmentObject var here: Here
    @Environment(\.openURL) private var openURL
    @State private var copied = false

    private var text: String? {
        here.location.map { String(format: "%.5f, %.5f", $0.coordinate.latitude, $0.coordinate.longitude) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Emergenza").font(.largeTitle.bold())
                Button { if let u = URL(string: "tel://112") { openURL(u) } } label: {
                    Label("Chiama il 112", systemImage: "phone.fill").font(.title2.bold()).frame(maxWidth: .infinity, minHeight: 72)
                }.buttonStyle(.borderedProminent).tint(.red)

                Text("La tua posizione").font(.headline)
                if let l = here.location, let text {
                    Text(text).font(.system(.title, design: .rounded).bold()).monospacedDigit().textSelection(.enabled)
                    Text("Quota \(Fmt.m(l.altitude)) m · precisione \(Fmt.m(l.horizontalAccuracy)) m · ore \(l.timestamp.formatted(date: .omitted, time: .shortened))")
                        .foregroundStyle(.secondary)
                    HStack {
                        Button { UIPasteboard.general.string = text; copied = true } label: {
                            Label(copied ? "Copiata" : "Copia", systemImage: "doc.on.doc").frame(maxWidth: .infinity, minHeight: 44)
                        }
                        ShareLink(item: "Ho bisogno di aiuto. Sono qui: \(text) https://maps.apple.com/?ll=\(text.replacingOccurrences(of: " ", with: ""))") {
                            Label("Condividi", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 44)
                        }
                    }.buttonStyle(.bordered)
                } else {
                    Text(here.denied ? "Attiva la posizione per Carve nelle Impostazioni." : "Cerco la posizione…").foregroundStyle(.secondary)
                }
                Text("L'app non avvisa nessuno da sola: devi chiamare tu. Leggi le coordinate all'operatore, tieni caldo il telefono e resta visibile.")
                    .foregroundStyle(.secondary)
            }.padding(24)
        }
        .onAppear { here.start() }
        .onDisappear { here.stop() }
    }
}

struct ScoreBox: View {
    let score: Score
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 18) {
                ScoreRing(value: score.total).frame(width: 92, height: 92)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Il tuo punteggio").font(.headline)
                    Text(score.tip).foregroundStyle(.secondary)
                }
            }
            ForEach(score.parts) { p in
                HStack {
                    Text(p.name)
                    Spacer()
                    ProgressView(value: Double(p.value), total: 100).tint(Theme.coral).frame(width: 130)
                    Text("\(p.value)").monospacedDigit().frame(width: 34, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
            Text("Indicativo: serve a confrontare le tue discese, non sostituisce un maestro.").font(.footnote).foregroundStyle(.secondary)
        }.card()
    }
}

/// Immagine da condividere: traccia delle discese e numeri della giornata.
struct DayCard: View {
    let summary: SessionSummary
    let score: Score?
    let legs: [[CLLocationCoordinate2D]]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(summary.start.formatted(date: .long, time: .omitted)).font(.title3.bold())
            Canvas { ctx, size in
                let all = legs.flatMap { $0 }
                guard let la0 = all.map(\.latitude).min(), let la1 = all.map(\.latitude).max(),
                      let lo0 = all.map(\.longitude).min(), let lo1 = all.map(\.longitude).max() else { return }
                let k = cos(la0 * .pi / 180)
                let w = max((lo1 - lo0) * k, 1e-6), h = max(la1 - la0, 1e-6)
                let s = min(size.width / w, size.height / h) * 0.94
                let ox = (size.width - w * s) / 2, oy = (size.height - h * s) / 2
                for l in legs {
                    var path = Path()
                    path.addLines(l.map { CGPoint(x: ox + ($0.longitude - lo0) * k * s, y: oy + (la1 - $0.latitude) * s) })
                    ctx.stroke(path, with: .color(Theme.peach), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                }
            }.frame(height: 300)
            HStack { item("\(summary.runs)", "discese"); item(Fmt.m(summary.descentVertical), "m dislivello") }
            HStack { item(Fmt.km(summary.descentDistance), "km sciati"); item(Fmt.kmh(summary.maxSpeed), "km/h max") }
            if let score { Text("Punteggio \(score.total)/100").font(.title3.bold()).foregroundStyle(Theme.peach) }
        }
        .foregroundStyle(.white).padding(28).frame(width: 360, height: 640, alignment: .leading)
        .background(Theme.night)
    }
    private func item(_ v: String, _ l: String) -> some View {
        VStack(alignment: .leading) {
            Text(v).font(.system(size: 36, weight: .bold, design: .rounded))
            Text(l).foregroundStyle(.white.opacity(0.7))
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

func fetchJSON<T: Decodable>(_ url: URL) async -> T? {
    guard let (d, _) = try? await URLSession.shared.data(from: url) else { return nil }
    return try? JSONDecoder().decode(T.self, from: d)
}
