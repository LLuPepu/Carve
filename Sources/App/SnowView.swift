import SwiftUI

/// Neve e meteo dei comprensori preferiti.
struct SnowView: View {
    @EnvironmentObject var store: LiftStore
    @AppStorage("preferiti") private var saved = ""
    @State private var weather: [String: Weather] = [:]
    @State private var loading = false
    @State private var adding = false
    @State private var open: Place?

    private var ids: [String] { saved.split(separator: ",").map(String.init) }
    private var resorts: [Resort] { ids.compactMap { i in store.data.resorts.first { $0.id == i } } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if resorts.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Dove vai a sciare?").font(.title2.bold())
                            Text("Aggiungi i tuoi comprensori: qui troverai neve stimata, temperatura e vento.").foregroundStyle(.secondary)
                            Button { adding = true } label: { Label("Aggiungi comprensorio", systemImage: "plus").frame(maxWidth: .infinity, minHeight: 34) }
                                .buttonStyle(.glassProminent)
                        }.card()
                    }
                    ForEach(resorts) { r in
                        Button { open = .resort(r) } label: { row(r) }.buttonStyle(.plain)
                            .contextMenu { Button("Rimuovi", role: .destructive) { saved = ids.filter { $0 != r.id }.joined(separator: ",") } }
                    }
                    if !resorts.isEmpty {
                        Text("Tieni premuto per rimuovere. Dati Open-Meteo: la neve è una stima del modello, senza quella programmata.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }.padding()
            }
            .background(Theme.snow)
            .navigationTitle("Neve")
            .toolbar { Button { adding = true } label: { Label("Aggiungi", systemImage: "plus") } }
            .refreshable { await load(force: true) }
            .sheet(isPresented: $adding) {
                SearchView(resortsOnly: true) { p in
                    adding = false
                    if case .resort(let r) = p, !ids.contains(r.id) { saved = (ids + [r.id]).joined(separator: ",") }
                }
            }
            .sheet(item: $open) { PlaceSheet(place: $0, go: nil).presentationDetents([.medium, .large]) }
        }
        .task(id: "\(saved)\(store.data.resorts.count)") { await load(force: false) }
    }

    private func row(_ r: Resort) -> some View {
        let w = weather[r.id], now = Weather.describe(w?.current.weather_code)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading) {
                    Text(r.name).font(.title3.bold()).multilineTextAlignment(.leading)
                    Text(w.map { "\(now.text) a \(Fmt.m($0.elevation)) m" } ?? (loading ? "Carico…" : "Dati non disponibili")).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: now.icon).font(.largeTitle).foregroundStyle(Theme.coral)
            }
            HStack {
                value(w?.snowDepth.map { Fmt.m($0) + " cm" }, "al suolo")
                value(w?.days.first?.snow.map { Fmt.m($0) + " cm" }, "oggi")
                value(w?.current.temperature_2m.map { Fmt.m($0) + "°" }, "ora")
            }
        }.card()
    }

    private func value(_ v: String?, _ label: String) -> some View {
        VStack(alignment: .leading) {
            Text(v ?? "–").font(.system(.title2, design: .rounded).bold())
            Text(label).font(.subheadline).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func load(force: Bool) async {
        loading = true
        for r in resorts where force || weather[r.id] == nil {
            let w: Weather? = await fetchJSON(Weather.url(r.center))
            if let w { weather[r.id] = w }
        }
        loading = false
    }
}
