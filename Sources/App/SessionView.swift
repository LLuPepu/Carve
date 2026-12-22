import Charts
import MapKit
import SwiftUI

private struct ProfilePoint: Identifiable { let id: Int; let t: Date; let alt: Double }
private struct Leg: Identifiable { let id: Int; let kind: SegmentKind; let coords: [CLLocationCoordinate2D] }

struct SessionView: View {
    let store: SessionStore
    let summary: SessionSummary
    @EnvironmentObject var lifts: LiftStore
    @State private var session: SkiSession?
    @State private var segments: [SegmentStats] = []
    @State private var legs: [Leg] = []
    @State private var profile: [ProfilePoint] = []
    @State private var liftNames: [Int: String] = [:]
    @State private var gpx: URL?
    @State private var failed = false
    @State private var card: Image?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if legs.isEmpty && !failed && session == nil { ProgressView().frame(maxWidth: .infinity, minHeight: 320) } else { Map {
                    ForEach(legs) { l in
                        MapPolyline(coordinates: l.coords)
                            .stroke(l.kind == .descent ? Theme.coral : Theme.plum, lineWidth: l.kind == .descent ? 4 : 2)
                    }
                }
                .mapStyle(.hybrid(elevation: .realistic))
                .frame(height: 320).clipShape(RoundedRectangle(cornerRadius: 28)) }
                HStack(spacing: 16) {
                    Label("Discese", systemImage: "circle.fill").foregroundStyle(Theme.coral)
                    Label("Risalite", systemImage: "circle.fill").foregroundStyle(Theme.plum)
                }.font(.caption)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    Stat(label: "Discese", value: "\(summary.runs)")
                    Stat(label: "Velocità max", value: Fmt.kmh(summary.maxSpeed), unit: "km/h")
                    Stat(label: "Dislivello", value: Fmt.m(summary.descentVertical), unit: "m")
                    Stat(label: "Sciati", value: Fmt.km(summary.descentDistance), unit: "km")
                    Stat(label: "Curve", value: "\(summary.turns)")
                    Stat(label: "Inclinazione max", value: Fmt.deg(summary.maxEdge))
                }

                if let q = dayScore { ScoreBox(score: q) }
                if let card {
                    ShareLink(item: card, preview: SharePreview("La mia giornata", image: card)) {
                        Label("Condividi la giornata", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 36)
                    }.buttonStyle(.glass)
                }

                if !profile.isEmpty {
                    Text("Quota").font(.title3.bold())
                    Chart(profile) { p in
                        LineMark(x: .value("Ora", p.t), y: .value("Quota", p.alt)).foregroundStyle(Theme.coral)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 170)
                }

                Text("Tratti").font(.title3.bold())
                ForEach(segments) { row($0) }

                if let s = session {
                    Text("Curve rilevate con la AirPod per il \(Int((s.airPodsShare * 100).rounded()))% del tempo, il resto con l'iPhone.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if failed { Text("Non riesco a leggere questa giornata.").foregroundStyle(Theme.plum) }
            }
            .padding()
        }
        .background(Theme.snow)
        .navigationTitle(summary.start.formatted(date: .abbreviated, time: .omitted))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if let gpx { ShareLink(item: gpx) { Label("Esporta GPX", systemImage: "square.and.arrow.up") } } }
        .task { await load() }
    }

    private var dayScore: Score? {
        guard let s = session else { return nil }
        let runs = segments.filter { $0.kind == .descent }
        return Score(s.turns.filter { t in runs.contains { t.t >= $0.start && t.t <= $0.end } })
    }

    @ViewBuilder private func row(_ s: SegmentStats) -> some View {
        if s.kind == .descent {
            let n = segments.filter { $0.kind == .descent && $0.id <= s.id }.count
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Discesa \(n)").font(.headline).foregroundStyle(Theme.coral)
                    Spacer()
                    Text(s.start.formatted(date: .omitted, time: .shortened)).foregroundStyle(.secondary)
                }
                Text("\(Fmt.m(s.vertical)) m di dislivello · \(Fmt.km(s.distance)) km · \(Fmt.time(s.movingTime))")
                Text("Media \(Fmt.kmh(s.avgSpeed)) · max \(Fmt.kmh(s.maxSpeed)) km/h")
                Text("\(s.turns) curve, \(Fmt.m(s.turnsPerMinute)) al minuto")
                if let a = s.avgEdge { Text("Inclinazione media per curva \(Fmt.deg(a)) · max \(Fmt.deg(s.maxEdge))") }
                if let g = s.maxG { Text("Forza massima in curva " + String(format: "%.1f", g) + " G") }
                if let q = s.score { Text("Punteggio \(q.total)/100 · \(q.tip)").foregroundStyle(Theme.coral) }
            }
            .card()
        } else {
            HStack {
                Image(systemName: "arrow.up.right").foregroundStyle(Theme.plum)
                Text(liftNames[s.id] ?? "Risalita")
                Spacer()
                Text("+\(Fmt.m(s.vertical)) m · \(Fmt.time(s.end.timeIntervalSince(s.start)))").foregroundStyle(.secondary)
            }
            .font(.subheadline).padding(.horizontal, 14)
        }
    }

    private func load() async {
        guard session == nil else { return }
        guard let s = await store.load(summary.id) else { failed = true; return }
        let data = lifts.data
        let p = s.points
        segments = Analysis.allStats(p, s.turns)
        legs = Analysis.segments(p).map { g in
            Leg(id: g.start, kind: g.kind, coords: stride(from: g.start, through: g.end, by: 3).map {
                CLLocationCoordinate2D(latitude: p[$0].lat, longitude: p[$0].lon)
            } + [CLLocationCoordinate2D(latitude: p[g.end].lat, longitude: p[g.end].lon)])
        }
        profile = stride(from: 0, to: p.count, by: max(1, p.count / 400)).map { ProfilePoint(id: $0, t: p[$0].t, alt: p[$0].alt) }
        for g in Analysis.segments(p) where g.kind == .ascent {
            if let l = data.match(from: Coord(lat: p[g.start].lat, lon: p[g.start].lon),
                                  to: Coord(lat: p[g.end].lat, lon: p[g.end].lon)) { liftNames[g.start] = l.title }
        }
        let day = s.start.formatted(.iso8601.year().month().day())
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sciata-\(day).gpx")
        if (try? Analysis.gpx(s).write(to: url, atomically: true, encoding: .utf8)) != nil { gpx = url }
        session = s
        let r = ImageRenderer(content: DayCard(summary: summary, score: dayScore, legs: legs.filter { $0.kind == .descent }.map(\.coords)))
        r.scale = 3
        if let i = r.uiImage { card = Image(uiImage: i) }
    }
}
