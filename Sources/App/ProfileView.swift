import Charts
import SwiftUI
import UniformTypeIdentifiers

struct ProfileView: View {
    @ObservedObject var store: SessionStore
    let record: () -> Void
    @AppStorage("nome") private var name = ""
    @State private var page = 0
    @State private var season: String?
    @State private var importing = false
    @State private var importFailed = false
    @State private var editing = false

    private var seasons: [String] { Array(Set(store.summaries.map(\.season))).sorted(by: >) }
    private var days: [SessionSummary] { store.summaries.filter { season == nil || $0.season == season } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    seasonCard
                    Picker("Sezione", selection: $page) {
                        Text("Giornate").tag(0); Text("Traguardi").tag(1); Text("Dati").tag(2)
                    }.pickerStyle(.segmented)
                    if seasons.count > 1, page != 1 {
                        Picker("Stagione", selection: $season) {
                            Text("Tutte le stagioni").tag(String?.none)
                            ForEach(seasons, id: \.self) { Text($0).tag(String?.some($0)) }
                        }
                    }
                    switch page {
                    case 0: list
                    case 1: badges
                    default: charts
                    }
                }.padding()
            }
            .background(Theme.snow)
            .navigationTitle("Profilo")
            .toolbar { Button { importing = true } label: { Label("Importa GPX", systemImage: "square.and.arrow.down") } }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [UTType(filenameExtension: "gpx") ?? .xml, .xml]) { result in
            guard case .success(let url) = result else { return }
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            if let d = try? Data(contentsOf: url), let s = GPXReader.read(d) { store.save(s) } else { importFailed = true }
        }
        .alert("Importazione non riuscita", isPresented: $importFailed) { Button("OK", role: .cancel) {} } message: {
            Text("Il file non contiene un percorso con orari e quote.")
        }
        .alert("Il tuo nome", isPresented: $editing) {
            TextField("Nome", text: $name)
            Button("Fatto") {}
        }
    }

    private var header: some View {
        Button { editing = true } label: {
            HStack(spacing: 14) {
                Text(name.isEmpty ? "?" : String(name.prefix(1)).uppercased())
                    .font(.system(.title, design: .rounded).bold()).foregroundStyle(.white)
                    .frame(width: 66, height: 66).background(Theme.glow, in: Circle())
                VStack(alignment: .leading) {
                    Text(name.isEmpty ? "Come ti chiami?" : name).font(.title2.bold()).foregroundStyle(Color.primary)
                    Text("\(store.summaries.count) giornate salvate sul telefono").foregroundStyle(Color.secondary)
                }
            }
        }.buttonStyle(.plain)
    }

    private var seasonCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(season.map { "Stagione \($0)" } ?? "Tutte le stagioni").font(.headline)
            Text("\(Fmt.m(days.reduce(0) { $0 + $1.descentVertical })) m").font(.system(size: 46, weight: .heavy, design: .rounded))
            Text("in discesa").font(.headline)
            Spacer(minLength: 70)
            Text("\(days.count) giornate, \(days.reduce(0) { $0 + $1.runs }) discese, \(Fmt.km(days.reduce(0) { $0 + $1.descentDistance })) km").font(.subheadline.bold())
        }
        .foregroundStyle(.white).padding(22).frame(maxWidth: .infinity, alignment: .leading)
        .background { Peaks() }.clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
    }

    @ViewBuilder private var list: some View {
        if days.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("La prima giornata è da scrivere").font(.title3.bold())
                Text("Registrala con Carve, oppure importa un file GPX dall'orologio.").foregroundStyle(.secondary)
                Button(action: record) { Text("Registra").frame(maxWidth: .infinity, minHeight: 34) }.buttonStyle(.glassProminent)
            }.card()
        }
        ForEach(days) { d in
            DayRow(store: store, summary: d)
                .contextMenu { Button("Elimina", role: .destructive) { store.delete(d.id) } }
        }
    }

    private var badges: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible())], spacing: 14) {
            ForEach(Badge.all(store.summaries)) { b in
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: b.icon).font(.title).foregroundStyle(b.done ? Theme.coral : Color.secondary)
                    Spacer(minLength: 14)
                    Text(b.title).font(.headline)
                    Text(b.detail).font(.subheadline).foregroundStyle(.secondary)
                    ProgressView(value: b.progress).tint(Theme.coral)
                }
                .frame(minHeight: 140, alignment: .topLeading).card(b.done ? Theme.tileA : Theme.surface)
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder private var charts: some View {
        if days.isEmpty { Text("I grafici compaiono dopo la prima giornata.").foregroundStyle(.secondary).card() } else {
            VStack(alignment: .leading) {
                Text("Dislivello per giornata").font(.headline)
                Chart(days) { d in
                    BarMark(x: .value("Giorno", d.start, unit: .day), y: .value("Metri", d.descentVertical)).foregroundStyle(Theme.coral).cornerRadius(6)
                }.frame(height: 180)
            }.card()
            HStack(spacing: 14) {
                Stat(label: "Velocità max", value: Fmt.kmh(days.map(\.maxSpeed).max() ?? 0), unit: "km/h")
                Stat(label: "Punteggio migliore", value: days.compactMap(\.score).max().map(String.init) ?? "–")
            }
        }
    }
}
