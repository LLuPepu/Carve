import SwiftUI

struct CoachView: View {
    @ObservedObject var store: SessionStore
    let record: () -> Void
    @State private var last: SkiSession?
    @State private var score: Score?
    @State private var info: Info?

    private enum Info: String, Identifiable {
        case score, turns, tip, sensor
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    hero
                    Text("Ultima giornata").font(.title2.bold())
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible())], spacing: 14) {
                        tile(.score, "medal.fill", Theme.tileA, "Punteggio", score.map { "\($0.total) su 100" } ?? "Dopo 8 curve")
                        tile(.turns, "point.topleft.down.to.point.bottomright.curvepath", Theme.tileB, "Le tue curve", turnsText)
                        tile(.tip, "lightbulb.fill", Theme.tileD, "Consiglio", score?.tip ?? "Arriva con la prima giornata")
                        tile(.sensor, "airpodspro", Theme.tileC, "Sensori", sensorText)
                    }
                    Button(action: record) {
                        Label("Registra una giornata", systemImage: "record.circle").font(.headline).frame(maxWidth: .infinity, minHeight: 40)
                    }.buttonStyle(.glassProminent)
                }.padding()
            }
            .background(Theme.snow)
            .navigationTitle("Coach")
            .sheet(item: $info) { i in
                ScrollView { detail(i).padding(24) }.presentationDetents([.medium, .large])
            }
        }
        .task(id: store.summaries.first?.id) { await load() }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text(score == nil ? "Il Coach ti aspetta" : headline).font(.title.bold())
                    Text(last.map { $0.start.formatted(date: .long, time: .omitted) } ?? "Registra una giornata e ti dirò come scii.")
                }
                Spacer()
                if let s = score { ScoreRing(value: s.total, ink: .white).frame(width: 96, height: 96) }
            }
            Spacer(minLength: 90)
        }
        .foregroundStyle(.white).padding(22).frame(maxWidth: .infinity, alignment: .leading)
        .background { Peaks() }
        .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
    }

    private var headline: String {
        switch score?.total ?? 0 {
        case 80...: return "Gran bella sciata"
        case 60..<80: return "Stai andando bene"
        default: return "C'è da lavorare"
        }
    }
    private var turnsText: String {
        guard let s = store.summaries.first else { return "Numero, ritmo, inclinazione" }
        return "\(Fmt.m(Double(s.turns))) curve, max \(Fmt.deg(s.maxEdge))"
    }
    private var sensorText: String {
        guard let l = last else { return "iPhone e una AirPod" }
        return l.airPodsShare > 0.01 ? "AirPod per il \(Int((l.airPodsShare * 100).rounded()))% del tempo" : "Solo iPhone"
    }

    private func tile(_ i: Info, _ icon: String, _ color: Color, _ title: String, _ text: String) -> some View {
        Button { info = i } label: {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: icon).font(.title2).foregroundStyle(Theme.coral)
                Spacer(minLength: 24)
                Text(title).font(.headline).foregroundStyle(Color.primary)
                Text(text).font(.subheadline).foregroundStyle(Color.secondary).multilineTextAlignment(.leading).lineLimit(3)
            }
            .frame(minHeight: 130, alignment: .topLeading).card(color)
        }.buttonStyle(.plain)
    }

    @ViewBuilder private func detail(_ i: Info) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            switch i {
            case .score:
                if let s = score { ScoreBox(score: s) }
                Text("Media di ritmo, simmetria, inclinazione e forza in curva. Senza AirPod l'inclinazione non viene contata.")
            case .turns:
                Text("Le tue curve").font(.title.bold())
                if let s = store.summaries.first {
                    Stat(label: "Curve", value: Fmt.m(Double(s.turns)))
                    Stat(label: "Inclinazione massima della gamba", value: Fmt.deg(s.maxEdge))
                }
                Text("Una curva finisce quando cambi verso. L'inclinazione si misura solo con la AirPod calibrata.")
            case .tip:
                Text("Consiglio").font(.title.bold())
                Text(score?.tip ?? "Registra almeno 8 curve per ricevere il primo consiglio.").font(.title3)
                Text("Riguarda la voce più bassa del punteggio.").foregroundStyle(.secondary)
            case .sensor:
                Text("Sensori").font(.title.bold())
                Text("L'iPhone misura percorso, quota e velocità. Una AirPod sotto il ginocchio misura quanto inclini la gamba.")
            }
        }
    }

    private func load() async {
        guard let id = store.summaries.first?.id, let s = await store.load(id) else { last = nil; score = nil; return }
        let runs = Analysis.allStats(s.points, s.turns).filter { $0.kind == .descent }
        last = s
        score = Score(s.turns.filter { t in runs.contains { t.t >= $0.start && t.t <= $0.end } })
    }
}
