import MapKit
import SwiftUI

struct RecordView: View {
    @ObservedObject var recorder: Recorder
    @ObservedObject var sensor: BootSensor
    @ObservedObject var store: SessionStore
    @State private var camera: MapCameraPosition = .userLocation(followsHeading: false, fallback: .automatic)
    @State private var askStop = false
    @State private var showSOS = false
    @State private var showBoot = false
    @State private var watching = false

    var body: some View {
        NavigationStack {
            Group { if recorder.isRecording { live } else { ready } }
                .background(Theme.snow)
                .navigationTitle(recorder.isRecording ? "In pista" : "Registra")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showSOS = true } label: { Text("SOS").bold() }.tint(.red).buttonStyle(.glassProminent)
                    }
                }
        }
        .sheet(isPresented: $showSOS) { SOSView() }
        .sheet(isPresented: $showBoot) { BootView(sensor: sensor) }
        .confirmationDialog("Finire la giornata?", isPresented: $askStop, titleVisibility: .visible) {
            Button("Fine e salva", role: .destructive) { recorder.stop() }
            Button("Continua a registrare", role: .cancel) {}
        }
        .alert("Attenzione", isPresented: Binding(get: { recorder.problem != nil }, set: { if !$0 { recorder.problem = nil } })) {
            Button("Apri Impostazioni") {
                if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
            }
            Button("Chiudi", role: .cancel) {}
        } message: { Text(recorder.problem ?? "") }
        .onAppear { if sensor.calibration != nil, !watching { watching = true; sensor.start() } }
        .onDisappear { if watching { watching = false; sensor.stop() } }
    }

    // MARK: Prima di partire

    private var ready: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Button { recorder.start() } label: {
                    HStack(spacing: 16) {
                        Image(systemName: "play.fill").font(.title2).foregroundStyle(Color(red: 0.85, green: 0.26, blue: 0.18))
                            .frame(width: 60, height: 60).background(.white, in: Circle())
                        Text("Inizia a registrare").font(.title2.bold()).foregroundStyle(.white)
                        Spacer()
                    }
                    .padding(12).background(Theme.glow, in: Capsule())
                }.buttonStyle(.plain)

                Text("I tuoi sensori").font(.title3.bold())
                VStack(spacing: 16) {
                    device("iphone", "iPhone", "Tasca interna della giacca") {
                        Text("Pronto").font(.subheadline.bold()).foregroundStyle(.green)
                    }
                    Divider()
                    device("airpodspro", "AirPod", sensor.isReceiving ? "Collegata" : "Sotto il ginocchio, in una fascia") {
                        Button(sensor.calibration == nil ? "Collega" : "Controlla") { showBoot = true }.buttonStyle(.glass)
                    }
                }.card()

                Text("Le tue registrazioni").font(.title3.bold())
                if store.summaries.isEmpty {
                    Label("Ancora nessuna: la prima comparirà qui.", systemImage: "record.circle").foregroundStyle(.secondary).card()
                }
                ForEach(store.summaries.prefix(3)) { DayRow(store: store, summary: $0) }
            }.padding()
        }
    }

    private func device<T: View>(_ icon: String, _ name: String, _ text: String, @ViewBuilder _ trailing: () -> T) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.title2).foregroundStyle(Theme.coral)
                .frame(width: 50, height: 50).background(Theme.tileA, in: RoundedRectangle(cornerRadius: 15))
            VStack(alignment: .leading) {
                Text(name).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            trailing()
        }
    }

    // MARK: Durante la sciata

    private var live: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Map(position: $camera) {
                    UserAnnotation()
                    if recorder.trail.count > 1 { MapPolyline(coordinates: recorder.trail).stroke(Theme.coral, lineWidth: 5) }
                }
                .mapStyle(.standard(elevation: .realistic))
                .frame(height: 190).clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))

                HStack(alignment: .firstTextBaseline) {
                    Text(Fmt.kmh(recorder.speed)).font(.system(size: 96, weight: .heavy, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                    Text("km/h").font(.title2)
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text(recorder.altitude.map { Fmt.m($0) + " m" } ?? "–").font(.title2.bold()).monospacedDigit()
                        if let s = recorder.startDate { Text(s, style: .timer).monospacedDigit().multilineTextAlignment(.trailing) }
                    }
                }
                .foregroundStyle(.white).padding(.horizontal, 22).padding(.vertical, 8)
                .background(Theme.glow, in: RoundedRectangle(cornerRadius: 32, style: .continuous))

                if recorder.weakGPS { Label("Segnale GPS debole", systemImage: "location.slash").foregroundStyle(Theme.coral) }
                Label(sensorText, systemImage: recorder.usingBoot ? "airpodspro" : "iphone").font(.subheadline).foregroundStyle(.secondary)

                if let c = recorder.current, c.kind == .descent {
                    Text("Questa discesa").font(.title3.bold())
                    grid([("Curve", "\(c.turns)", ""), ("Ritmo", Fmt.m(c.turnsPerMinute), "al min"),
                          ("Dislivello", Fmt.m(c.vertical), "m"), ("Inclinazione", Fmt.deg(c.maxEdge), "max")])
                    if let q = c.score { ScoreBox(score: q) }
                }
                Text("Oggi").font(.title3.bold())
                let s = recorder.summary
                grid([("Discese", "\(s?.runs ?? 0)", ""), ("Velocità", Fmt.kmh(s?.maxSpeed ?? 0), "max km/h"),
                      ("Dislivello", Fmt.m(s?.descentVertical ?? 0), "m"), ("Sciati", Fmt.km(s?.descentDistance ?? 0), "km")])
                Button { askStop = true } label: { Text("Fine giornata").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 50) }
                    .buttonStyle(.glassProminent).tint(.red)
            }.padding()
        }
    }

    private var sensorText: String {
        guard recorder.usingBoot else { return "Curve contate con l'iPhone: AirPod non collegata" }
        return sensor.calibration == nil ? "AirPod collegata, non calibrata" : "AirPod sulla gamba, \(Fmt.deg(sensor.edge.map(abs)))"
    }

    private func grid(_ items: [(String, String, String)]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            ForEach(items, id: \.0) { Stat(label: $0.0, value: $0.1, unit: $0.2) }
        }
    }
}

struct DayRow: View {
    let store: SessionStore
    let summary: SessionSummary
    var body: some View {
        NavigationLink { SessionView(store: store, summary: summary) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(summary.start.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.headline).foregroundStyle(Color.primary)
                    Text("\(summary.runs) discese, \(Fmt.m(summary.descentVertical)) m, max \(Fmt.kmh(summary.maxSpeed)) km/h")
                        .font(.subheadline).foregroundStyle(Color.secondary).multilineTextAlignment(.leading)
                }
                Spacer()
                if let s = summary.score { Text("\(s)").font(.system(.title, design: .rounded).bold()).foregroundStyle(Theme.coral) }
                Image(systemName: "chevron.right").foregroundStyle(Color.secondary)
            }.card()
        }.buttonStyle(.plain)
    }
}
