import Foundation

/// Un punto del percorso, circa uno al secondo.
struct TrackPoint: Codable, Equatable {
    var t: Date
    var lat: Double
    var lon: Double
    var alt: Double
    /// Velocità in m/s.
    var speed: Double
}

/// Una curva completata.
struct Turn: Codable, Equatable {
    var t: Date
    var duration: Double
    var isLeft: Bool
    /// Inclinazione laterale massima dello scarpone, in gradi. Nil senza AirPods calibrate.
    var maxEdge: Double?
    /// Forza massima in curva, in G.
    var maxG: Double? = nil
}

struct SkiSession: Codable, Identifiable {
    var id: UUID
    var start: Date
    var end: Date
    var points: [TrackPoint]
    var turns: [Turn]
    /// Frazione della registrazione in cui i dati arrivavano dalle AirPods (0...1).
    var airPodsShare: Double
}

enum SegmentKind: String, Codable { case descent, ascent }

/// Tratto continuo di discesa o di risalita, come indici nel vettore dei punti.
struct Segment: Equatable, Identifiable {
    var kind: SegmentKind
    var start: Int
    var end: Int
    var id: Int { start }
}

struct SegmentStats: Identifiable {
    var id: Int
    var kind: SegmentKind
    var start: Date
    var end: Date
    var vertical: Double
    var distance: Double
    /// m/s
    var maxSpeed: Double
    /// m/s, calcolata solo mentre ti muovi.
    var avgSpeed: Double
    var movingTime: Double
    var turns: Int
    var turnsPerMinute: Double
    var maxEdge: Double?
    var avgEdge: Double?
    var maxG: Double?
    var score: Score?
}

struct SessionSummary: Codable, Identifiable {
    var id: UUID
    var start: Date
    var end: Date
    var runs: Int
    var descentVertical: Double
    var descentDistance: Double
    var maxSpeed: Double
    var turns: Int
    var maxEdge: Double?
    var score: Int? = nil

    /// La stagione va da luglio a giugno: "2026/27".
    var season: String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: start)
        let y = (c.year ?? 0) - ((c.month ?? 1) < 7 ? 1 : 0)
        return "\(y)/" + String(format: "%02d", (y + 1) % 100)
    }
}

/// Traguardi calcolati dalle giornate salvate.
struct Badge: Identifiable {
    let title: String
    let detail: String
    let icon: String
    let progress: Double
    var id: String { title }
    var done: Bool { progress >= 1 }

    static func all(_ s: [SessionSummary]) -> [Badge] {
        func total(_ f: (SessionSummary) -> Double) -> Double { s.reduce(0) { $0 + f($1) } }
        func best(_ f: (SessionSummary) -> Double) -> Double { s.map(f).max() ?? 0 }
        return [
            Badge(title: "Prima traccia", detail: "Registra una giornata", icon: "flag.fill", progress: Double(min(1, s.count))),
            Badge(title: "Giornata piena", detail: "15 discese in un giorno", icon: "sun.max.fill", progress: min(1, best { Double($0.runs) } / 15)),
            Badge(title: "Un Everest", detail: "8.849 m in discesa in totale", icon: "mountain.2.fill", progress: min(1, total(\.descentVertical) / 8849)),
            Badge(title: "Mille curve", detail: "1.000 curve in totale", icon: "point.topleft.down.to.point.bottomright.curvepath", progress: min(1, total { Double($0.turns) } / 1000)),
            Badge(title: "Cento chilometri", detail: "100 km sugli sci", icon: "road.lanes", progress: min(1, total(\.descentDistance) / 100_000)),
            Badge(title: "Settimana bianca", detail: "6 giornate registrate", icon: "calendar", progress: min(1, Double(s.count) / 6)),
        ]
    }
}
