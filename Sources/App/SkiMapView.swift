import Charts
import MapKit
import SwiftUI

extension Coord {
    var cl: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
}

/// Qualsiasi cosa si possa toccare o cercare sulla mappa.
enum Place: Identifiable {
    case lift(Lift), piste(Piste), hut(Resort), resort(Resort)
    var id: String {
        switch self {
        case .lift(let l): return "l\(l.id)"
        case .piste(let p): return "p\(p.id)"
        case .hut(let h): return "h\(h.id)"
        case .resort(let r): return "r\(r.id)"
        }
    }
    var title: String {
        switch self {
        case .lift(let l): return l.title
        case .piste(let p): return p.title
        case .hut(let h): return h.name
        case .resort(let r): return r.name
        }
    }
    /// Per impianti e piste si arriva alla partenza.
    var target: Coord {
        switch self {
        case .lift(let l): return l.coords[0]
        case .piste(let p): return p.coords[0]
        case .hut(let h): return h.center
        case .resort(let r): return r.center
        }
    }
    var subtitle: String {
        switch self {
        case .lift(let l): return l.typeName
        case .piste(let p): return "\(p.difficultyName.prefix(1).uppercased())\(p.difficultyName.dropFirst()) · \(Fmt.m(p.length)) m"
        case .hut: return "Rifugio"
        case .resort: return "Comprensorio"
        }
    }
}

private struct Cluster: Identifiable {
    let id: String
    var count: Int
    var lat: Double
    var lon: Double
    var center: CLLocationCoordinate2D { .init(latitude: lat / Double(count), longitude: lon / Double(count)) }
}

func pisteColor(_ level: Int) -> Color {
    switch level {
    case 0: return .green
    case 1: return .blue
    case 2: return .red
    default: return Color(white: 0.1)
    }
}

/// Targhetta con il numero della pista.
private struct PisteTag: View {
    let piste: Piste
    var body: some View {
        Text(piste.name.map { String($0.prefix(10)) } ?? "•").font(.caption.bold()).foregroundStyle(.white)
            .padding(.horizontal, 7).padding(.vertical, 4)
            .background(pisteColor(piste.level), in: RoundedRectangle(cornerRadius: 7))
    }
}

struct SkiMapView: View {
    @EnvironmentObject var store: LiftStore
    @EnvironmentObject var here: Here
    private static let home = CLLocationCoordinate2D(latitude: 42.8, longitude: 12.4)
    @State private var camera: MapCameraPosition = .camera(MapCamera(centerCoordinate: home, distance: 2_400_000))
    @State private var center = home
    @State private var span = 14.0
    @State private var distance = 2_400_000.0
    @State private var tilted = true
    @State private var satellite = false
    @State private var selected: Place?
    @State private var showList = false
    @State private var showLayers = false
    @State private var showSOS = false
    @State private var showPistes = true
    @State private var showHuts = true
    @AppStorage("maxLevel") private var maxLevel = 2
    @State private var route: [RouteStep] = []
    @State private var routeTitle = ""
    @State private var routing = false
    @State private var routeError: String?

    private var isClose: Bool { distance < 26_000 }
    private var isVeryClose: Bool { distance < 9_000 }

    private func inView(_ c: Coord) -> Bool {
        abs(c.lat - center.latitude) < span * 0.7 && abs(c.lon - center.longitude) < span
    }
    private var lifts: [Lift] { isClose ? store.data.lifts.filter { inView($0.center) } : [] }
    private var pistes: [Piste] { isClose && showPistes ? store.data.pistes.filter { inView($0.center) } : [] }
    private var huts: [Resort] { isVeryClose && showHuts ? store.data.huts.filter { inView($0.center) } : [] }
    private var nearest: Resort? {
        guard distance < 60_000 else { return nil }
        func d(_ r: Resort) -> Double { Geo.distance(r.center.lat, r.center.lon, center.latitude, center.longitude) }
        return store.data.resorts.filter { inView($0.center) }.min { d($0) < d($1) }
    }

    private var clusters: [Cluster] {
        guard !isClose else { return [] }
        let cell = max(span / 9, 0.02)
        var d: [String: Cluster] = [:]
        for l in store.data.lifts where inView(l.center) {
            let k = "\(Int((l.center.lat / cell).rounded(.down)))/\(Int((l.center.lon / cell).rounded(.down)))"
            var c = d[k] ?? Cluster(id: k, count: 0, lat: 0, lon: 0)
            c.count += 1; c.lat += l.center.lat; c.lon += l.center.lon
            d[k] = c
        }
        return Array(d.values)
    }

    var body: some View {
        map
            .overlay(alignment: .topTrailing) { buttons.padding(16) }
            .overlay(alignment: .topLeading) {
                Button { showSOS = true } label: { Text("SOS").font(.headline).foregroundStyle(.white).frame(width: 56, height: 56) }
                    .glassEffect(.regular.tint(.red).interactive(), in: .circle).padding(16)
            }
            .overlay(alignment: .bottomLeading) { bottom.padding(16) }
            .sheet(isPresented: $showSOS) { SOSView() }
            .sheet(isPresented: $showLayers) { layers.presentationDetents([.medium]) }
            .sheet(isPresented: $showList) {
                SearchView { p in
                    showList = false
                    fly(p.target.cl, 9_000)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { selected = p }
                }
            }
            .sheet(item: $selected) { p in
                PlaceSheet(place: p) { selected = nil; go(to: p) }.presentationDetents([.medium, .large])
            }
            .alert("Mappa", isPresented: Binding(
                get: { store.error != nil || routeError != nil },
                set: { if !$0 { store.error = nil; routeError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(routeError ?? store.error ?? "") }
            .onAppear { here.start() }
            .onDisappear { here.stop() }
    }

    private var map: some View {
        Map(position: $camera) {
            UserAnnotation()
            ForEach(clusters) { c in
                Annotation("", coordinate: c.center) {
                    Button { fly(c.center, distance / 3.5) } label: {
                        Text("\(c.count)").font(.subheadline.bold()).monospacedDigit().foregroundStyle(.white)
                            .frame(minWidth: 36, minHeight: 36).padding(.horizontal, 4).background(Theme.glow, in: Capsule())
                    }
                    .accessibilityLabel("\(c.count) impianti, ingrandisci")
                }
            }
            ForEach(pistes) { p in
                MapPolyline(coordinates: p.coords.map(\.cl)).stroke(pisteColor(p.level), lineWidth: 4)
            }
            ForEach(lifts) { l in
                MapPolyline(coordinates: l.coords.map(\.cl)).stroke(Theme.night, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            }
            ForEach(isVeryClose ? pistes : []) { p in
                Annotation("", coordinate: p.center.cl) {
                    Button { selected = .piste(p) } label: { PisteTag(piste: p) }.accessibilityLabel(p.title)
                }
            }
            ForEach(lifts) { l in
                Annotation(isVeryClose ? l.title : "", coordinate: l.center.cl) {
                    dot("cablecar.fill", Theme.night) { selected = .lift(l) }.accessibilityLabel(l.title)
                }
            }
            ForEach(huts) { h in
                Annotation(h.name, coordinate: h.center.cl) { dot("fork.knife", .brown) { selected = .hut(h) } }
            }
            ForEach(route) { s in
                MapPolyline(coordinates: s.coords.map(\.cl)).stroke(Theme.coral, lineWidth: 9)
            }
        }
        .mapStyle(satellite ? .hybrid(elevation: .realistic) : .standard(elevation: .realistic))
        .mapControls { }
        .onMapCameraChange(frequency: .onEnd) { c in
            center = c.camera.centerCoordinate
            distance = c.camera.distance
            // Con la mappa inclinata la regione arriva all'orizzonte: qui si limita.
            span = min(c.region.span.latitudeDelta, c.camera.distance / 111_000 * 2)
        }
    }

    private var buttons: some View {
        GlassEffectContainer(spacing: 12) {
            VStack(spacing: 12) {
                control("magnifyingglass", "Cerca") { showList = true }
                control("square.3.layers.3d", "Livelli") { showLayers = true }
                control(tilted ? "view.2d" : "view.3d", tilted ? "Vista dall'alto" : "Vista 3D") {
                    tilted.toggle(); fly(center, distance)
                }
                control("location.fill", "La mia posizione") {
                    if let l = here.location { fly(l.coordinate, 7_000) } else { routeError = "Non conosco ancora la tua posizione." }
                }
            }
        }
    }

    private func control(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.title3.weight(.semibold)).foregroundStyle(Color.primary).frame(width: 56, height: 56) }
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel(label)
    }

    private var layers: some View {
        NavigationStack {
            Form {
                Toggle("Piste", isOn: $showPistes)
                Toggle("Rifugi", isOn: $showHuts)
                Toggle("Vista satellitare", isOn: $satellite)
                Picker("Percorsi fino a", selection: $maxLevel) {
                    Text("Piste blu").tag(1)
                    Text("Piste rosse").tag(2)
                    Text("Piste nere").tag(3)
                }
                Section {
                    Button("Aggiorna piste e impianti") { Task { await store.update() } }.disabled(store.isUpdating)
                } footer: { Text("\(store.data.lifts.count) impianti e \(store.data.pistes.count) piste. © OpenStreetMap contributors") }
            }
            .navigationTitle("Livelli").navigationBarTitleDisplayMode(.inline)
        }
    }

    private func dot(_ icon: String, _ color: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.caption).foregroundStyle(.white).padding(7).background(color, in: Circle())
                .overlay { Circle().stroke(.white, lineWidth: 1.5) }
        }
    }

    @ViewBuilder private var bottom: some View {
        if !route.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(routeTitle).font(.headline)
                    Spacer()
                    Button("Chiudi") { route = [] }
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(route) { s in
                            HStack {
                                Circle().fill(s.kind == .piste ? pisteColor(s.level) : (s.kind == .lift ? Theme.night : Color.gray)).frame(width: 12, height: 12)
                                Text(s.title)
                                Spacer()
                                Text("\(Fmt.m(s.length)) m").foregroundStyle(.secondary)
                            }
                        }
                    }
                }.frame(maxHeight: 150)
                Text("Verifica sul posto che piste e impianti siano aperti e segui la segnaletica.").font(.caption)
            }
            .padding(18).glassEffect(.regular, in: .rect(cornerRadius: 28))
        } else if store.isUpdating || routing {
            HStack { ProgressView(); Text(routing ? "Cerco il percorso…" : "Scarico piste e impianti…") }
                .padding(.horizontal, 18).frame(minHeight: 50).glassEffect(.regular, in: .capsule)
        } else if let r = nearest {
            Button { selected = .resort(r) } label: {
                HStack { Text(r.name).font(.headline).lineLimit(1); Image(systemName: "chevron.up") }
                    .foregroundStyle(Color.primary).padding(.horizontal, 20).frame(minHeight: 54)
            }.glassEffect(.regular.interactive(), in: .capsule)
        }
    }

    private func fly(_ c: CLLocationCoordinate2D, _ d: Double) {
        withAnimation { camera = .camera(MapCamera(centerCoordinate: c, distance: d, heading: 0, pitch: tilted && d < 100_000 ? 62 : 0)) }
    }

    private func go(to p: Place) {
        guard let l = here.location else { routeError = "Non conosco ancora la tua posizione."; return }
        let a = Coord(lat: l.coordinate.latitude, lon: l.coordinate.longitude), b = p.target, data = store.data, level = maxLevel
        guard Geo.distance(a.lat, a.lon, b.lat, b.lon) < 30_000 else {
            routeError = "Sei troppo lontano per arrivarci con gli sci. Usa le indicazioni in auto."; return
        }
        routing = true
        Task {
            let r = await Task.detached { () -> [RouteStep]? in Router.route(from: a, to: b, data: data, maxLevel: level) }.value
            routing = false
            if let r, !r.isEmpty { route = r; routeTitle = "Verso \(p.title)"; fly(a.cl, 7_000) }
            else if r != nil { routeError = "Sei già arrivato." }
            else { routeError = "Non trovo un percorso con le piste scelte. Prova a includere piste più difficili dai Livelli." }
        }
    }
}

struct PlaceSheet: View {
    let place: Place
    let go: (() -> Void)?
    @State private var weather: Weather?
    @State private var slope: SlopeProfile?
    @State private var failed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading) {
                    Text(place.title).font(.title2.bold())
                    Text(place.subtitle).foregroundStyle(.secondary)
                }
                HStack {
                    if case .resort = place {} else if let go {
                        Button(action: go) { Label("Con gli sci", systemImage: "figure.skiing.downhill").frame(maxWidth: .infinity, minHeight: 44) }
                            .buttonStyle(.glassProminent)
                    }
                    Button(action: drive) { Label("In auto", systemImage: "car.fill").frame(maxWidth: .infinity, minHeight: 44) }
                        .buttonStyle(.glass)
                }
                if let s = slope {
                    Text("Pendenza").font(.headline)
                    Text("Media \(Fmt.m(s.average))% · tratto più ripido circa \(Fmt.m(s.steepest))% · dislivello \(Fmt.m(s.drop)) m")
                    Chart(s.points) { p in
                        LineMark(x: .value("Metri", p.distance), y: .value("Quota", p.altitude)).foregroundStyle(Theme.coral)
                    }
                    .chartYScale(domain: .automatic(includesZero: false)).frame(height: 130)
                }
                if let w = weather { weatherBox(w) }
                else if failed { Text("Meteo non disponibile senza connessione.").foregroundStyle(.secondary) }
                else { ProgressView() }
            }.padding(20)
        }
        .task {
            async let w: Weather? = fetchJSON(Weather.url(place.target))
            if case .piste(let p) = place {
                let s = SlopeProfile.samples(p.coords)
                let e: SlopeProfile.Response? = await fetchJSON(SlopeProfile.url(s))
                if let e { slope = SlopeProfile(samples: s, elevations: e.elevation) }
            }
            weather = await w
            failed = weather == nil
        }
    }

    @ViewBuilder private func weatherBox(_ w: Weather) -> some View {
        let now = Weather.describe(w.current.weather_code)
        Text("Meteo a \(Fmt.m(w.elevation)) m").font(.headline)
        Label("\(now.text), \(w.current.temperature_2m.map { Fmt.m($0) } ?? "–")° · raffiche \(w.current.wind_gusts_10m.map { Fmt.m($0) } ?? "–") km/h", systemImage: now.icon)
        if let d = w.snowDepth { Text("Neve al suolo stimata: \(Fmt.m(d)) cm") }
        ForEach(w.days) { d in
            HStack {
                Image(systemName: Weather.describe(d.code).icon).frame(width: 28)
                Text(dayName(d.id))
                Spacer()
                Text("\(Fmt.m(d.low ?? 0))° / \(Fmt.m(d.high ?? 0))°").monospacedDigit()
                Text("neve \(Fmt.m(d.snow ?? 0)) cm").foregroundStyle(.secondary).monospacedDigit()
            }
        }
        Text("Dati Open-Meteo. La neve è una stima del modello, senza quella programmata.").font(.caption).foregroundStyle(.secondary)
    }

    private func dayName(_ iso: String) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: iso) else { return iso }
        f.locale = Locale(identifier: "it_IT"); f.dateFormat = "EEE d"
        return f.string(from: d)
    }

    private func drive() {
        let i = MKMapItem(placemark: MKPlacemark(coordinate: place.target.cl))
        i.name = place.title
        i.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }
}

struct SearchView: View {
    @EnvironmentObject var store: LiftStore
    var resortsOnly = false
    let pick: (Place) -> Void
    @State private var text = ""

    private var results: [(String, [Place])] {
        let d = store.data
        func hit(_ s: String?) -> Bool { s?.localizedStandardContains(text) ?? false }
        guard text.count > 1, !resortsOnly else { return [("Comprensori", d.resorts.filter { text.isEmpty || hit($0.name) }.map { Place.resort($0) })].filter { !$0.1.isEmpty } }
        return [("Comprensori", d.resorts.filter { hit($0.name) }.map { Place.resort($0) }),
                ("Impianti", d.lifts.filter { hit($0.name) }.map { Place.lift($0) }),
                ("Piste", d.pistes.filter { hit($0.name) }.map { Place.piste($0) }),
                ("Rifugi", d.huts.filter { hit($0.name) }.map { Place.hut($0) })].filter { !$0.1.isEmpty }
    }

    var body: some View {
        let found = results
        NavigationStack {
            List {
                ForEach(found, id: \.0) { group in
                    Section(group.0) {
                        ForEach(group.1) { p in
                            Button { pick(p) } label: { LabeledContent(p.title, value: p.subtitle) }
                        }
                    }
                }
            }
            .overlay { if found.isEmpty { ContentUnavailableView.search(text: text) } }
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: resortsOnly ? "Comprensorio" : "Comprensorio, impianto, pista, rifugio")
            .navigationTitle("Cerca").navigationBarTitleDisplayMode(.inline)
        }
    }
}
