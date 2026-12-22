import Foundation

/// Le giornate restano solo sul telefono, un file ciascuna.
final class SessionStore: ObservableObject {
    @Published private(set) var summaries: [SessionSummary] = []
    private let dir: URL
    private let queue = DispatchQueue(label: "scia.sessions")

    init() {
        dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("giornate")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        summaries = files.filter { $0.lastPathComponent.hasSuffix(".riepilogo.json") }
            .compactMap { try? JSONDecoder().decode(SessionSummary.self, from: Data(contentsOf: $0)) }
            .sorted { $0.start > $1.start }
    }

    private func file(_ id: UUID) -> URL { dir.appendingPathComponent("\(id.uuidString).json") }
    private func summaryFile(_ id: UUID) -> URL { dir.appendingPathComponent("\(id.uuidString).riepilogo.json") }

    func save(_ s: SkiSession) {
        queue.async {
            let sum = Analysis.summary(s)
            // Leggibili anche a telefono bloccato, altrimenti il salvataggio in pista fallirebbe.
            let opt: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
            try? JSONEncoder().encode(s).write(to: self.file(s.id), options: opt)
            try? JSONEncoder().encode(sum).write(to: self.summaryFile(s.id), options: opt)
            DispatchQueue.main.async {
                self.summaries = ([sum] + self.summaries.filter { $0.id != s.id }).sorted { $0.start > $1.start }
            }
        }
    }

    func load(_ id: UUID) async -> SkiSession? {
        let url = file(id)
        return await Task.detached { () -> SkiSession? in
            guard let d = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode(SkiSession.self, from: d)
        }.value
    }

    func delete(_ id: UUID) {
        summaries.removeAll { $0.id == id }
        let urls = [file(id), summaryFile(id)]
        queue.async { for u in urls { try? FileManager.default.removeItem(at: u) } }
    }
}

/// Impianti d'Italia da OpenStreetMap: prima quelli dentro l'app, poi aggiornabili.
@MainActor
final class LiftStore: ObservableObject {
    @Published private(set) var data = LiftData()
    @Published private(set) var isUpdating = false
    @Published private(set) var updated: Date?
    @Published var error: String?

    private var cache: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("impianti.json")
    }

    func load() async {
        guard data.lifts.isEmpty else { return }
        let urls = [cache, Bundle.main.url(forResource: "impianti", withExtension: "json")].compactMap { $0 }
        for u in urls {
            let parsed = await Task.detached { () -> LiftData? in
                guard let d = try? Data(contentsOf: u) else { return nil }
                return try? LiftData.parse(d)
            }.value
            if let parsed, !parsed.lifts.isEmpty {
                data = parsed
                updated = (try? FileManager.default.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date
                return
            }
        }
        await update()
    }

    func update() async {
        guard !isUpdating else { return }
        isUpdating = true
        defer { isUpdating = false }
        var form = URLComponents()
        form.queryItems = [URLQueryItem(name: "data", value: LiftData.query)]
        var r = URLRequest(url: URL(string: "https://overpass-api.de/api/interpreter")!)
        r.httpMethod = "POST"
        r.timeoutInterval = 260
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.setValue("Carve/1.0 (app personale)", forHTTPHeaderField: "User-Agent")
        r.httpBody = form.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        do {
            let (d, resp) = try await URLSession.shared.data(for: r)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let parsed = try await Task.detached { try LiftData.parse(d) }.value
            guard !parsed.lifts.isEmpty else { throw URLError(.zeroByteResource) }
            let dir = cache.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? d.write(to: cache, options: .atomic)
            data = parsed
            updated = Date()
        } catch {
            self.error = "Non riesco a scaricare gli impianti. Controlla la connessione e riprova fra qualche minuto."
        }
    }
}
