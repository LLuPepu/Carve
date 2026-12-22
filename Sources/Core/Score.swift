import Foundation

/// Punteggio indicativo 0-100. Le soglie sono scelte a buon senso, non validate da maestri.
struct Score: Equatable {
    struct Part: Equatable, Identifiable {
        let name: String
        let value: Int
        let tip: String
        var id: String { name }
    }
    let parts: [Part]
    var total: Int { parts.reduce(0) { $0 + $1.value } / parts.count }
    /// Il consiglio riguarda la voce più bassa.
    var tip: String {
        let low = parts.min { $0.value < $1.value }!
        return low.value >= 85 ? "Sciata molto regolare, prova un terreno un po' più impegnativo." : low.tip
    }

    /// Servono almeno 8 curve per dire qualcosa di sensato.
    init?(_ turns: [Turn]) {
        guard turns.count >= 8 else { return nil }
        func scale(_ x: Double, _ zero: Double, _ full: Double) -> Int {
            Int((max(0, min(1, (x - zero) / (full - zero))) * 100).rounded())
        }
        func mean(_ v: [Double]) -> Double { v.reduce(0, +) / Double(v.count) }
        func ratio(_ a: [Double], _ b: [Double]) -> Double? {
            guard a.count > 2, b.count > 2 else { return nil }
            let x = mean(a), y = mean(b)
            return max(x, y) > 0 ? min(x, y) / max(x, y) : nil
        }
        // I traversi lunghi non sono curve da giudicare.
        let good = turns.filter { $0.duration < 8 }
        guard good.count >= 8 else { return nil }
        let left = good.filter(\.isLeft), right = good.filter { !$0.isLeft }
        var p: [Part] = []

        let d = good.map(\.duration), m = mean(d)
        let cv = (mean(d.map { ($0 - m) * ($0 - m) })).squareRoot() / m
        p.append(Part(name: "Ritmo", value: scale(cv, 0.7, 0.1), tip: "Cerca un ritmo costante: conta a voce la durata di ogni curva."))

        let sym = [ratio(left.map(\.duration), right.map(\.duration)),
                   ratio(left.compactMap(\.maxEdge), right.compactMap(\.maxEdge))].compactMap { $0 }
        if let worst = sym.min() {
            let l = mean(left.map(\.duration)), r = mean(right.map(\.duration))
            let side = abs(l - r) / max(l, r) < 0.05 ? "un lato" : (l < r ? "le curve a sinistra" : "le curve a destra")
            p.append(Part(name: "Simmetria", value: scale(worst, 0.5, 0.95), tip: "Destra e sinistra sono diverse: cura di più \(side)."))
        }
        let edges = good.compactMap(\.maxEdge)
        if edges.count >= 8 {
            p.append(Part(name: "Inclinazione", value: scale(mean(edges), 8, 45), tip: "Inclina di più le gambe verso l'interno, su una pista facile e larga."))
        }
        let g = good.compactMap(\.maxG)
        if g.count >= 8 {
            p.append(Part(name: "Forza", value: scale(mean(g), 1.05, 1.9), tip: "Completa di più la curva prima di cambiare, senza forzare la velocità."))
        }
        parts = p
    }
}
