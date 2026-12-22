import Foundation

enum Geo {
    /// Distanza in metri fra due coordinate.
    static func distance(_ la1: Double, _ lo1: Double, _ la2: Double, _ lo2: Double) -> Double {
        let r = 6_371_000.0, k = Double.pi / 180
        let a = pow(sin((la2 - la1) * k / 2), 2)
            + cos(la1 * k) * cos(la2 * k) * pow(sin((lo2 - lo1) * k / 2), 2)
        return 2 * r * asin(min(1, a.squareRoot()))
    }
}

/// Divide la giornata in discese e risalite: un tratto finisce quando la quota
/// torna indietro di almeno `threshold` metri rispetto al punto più alto o più basso.
struct Segmenter {
    let threshold: Double
    private(set) var closed: [Segment] = []
    private(set) var direction: SegmentKind?
    private var start = 0
    private var hi = (i: 0, alt: -Double.infinity)
    private var lo = (i: 0, alt: Double.infinity)

    init(threshold: Double = 15) { self.threshold = threshold }

    mutating func add(_ i: Int, _ alt: Double) {
        switch direction {
        case nil:
            if alt > hi.alt { hi = (i, alt) }
            if alt < lo.alt { lo = (i, alt) }
            if alt - lo.alt >= threshold {
                direction = .ascent; start = lo.i; hi = (i, alt)
            } else if hi.alt - alt >= threshold {
                direction = .descent; start = hi.i; lo = (i, alt)
            }
        case .ascent:
            if alt >= hi.alt { hi = (i, alt) }
            else if hi.alt - alt >= threshold {
                closed.append(Segment(kind: .ascent, start: start, end: hi.i))
                direction = .descent; start = hi.i; lo = (i, alt)
            }
        case .descent:
            if alt <= lo.alt { lo = (i, alt) }
            else if alt - lo.alt >= threshold {
                closed.append(Segment(kind: .descent, start: start, end: lo.i))
                direction = .ascent; start = lo.i; hi = (i, alt)
            }
        }
    }

    /// Tratti chiusi più quello in corso.
    var all: [Segment] {
        guard let d = direction else { return closed }
        let end = d == .ascent ? hi.i : lo.i
        return closed + [Segment(kind: d, start: start, end: end)]
    }
}

enum Analysis {
    static let movingSpeed = 1.0

    static func segments(_ p: [TrackPoint]) -> [Segment] {
        var s = Segmenter()
        for (i, x) in p.enumerated() { s.add(i, x.alt) }
        return s.all
    }

    static func stats(_ s: Segment, _ p: [TrackPoint], _ turns: [Turn]) -> SegmentStats {
        var dist = 0.0, moving = 0.0, vmax = 0.0
        if s.end > s.start {
            for i in (s.start + 1)...s.end {
                let a = p[i - 1], b = p[i]
                let dt = b.t.timeIntervalSince(a.t)
                // Da fermo il GPS "balla": si somma solo il movimento vero.
                if b.speed >= movingSpeed {
                    dist += Geo.distance(a.lat, a.lon, b.lat, b.lon)
                    if dt < 30 { moving += dt }
                }
                // Mediana di tre valori, per scartare i picchi isolati del GPS.
                if i < s.end {
                    vmax = max(vmax, [a.speed, b.speed, p[i + 1].speed].sorted()[1])
                }
            }
        }
        let t0 = p[s.start].t, t1 = p[s.end].t
        let mine = s.kind == .descent ? turns.filter { $0.t >= t0 && $0.t <= t1 } : []
        let edges = mine.compactMap(\.maxEdge)
        return SegmentStats(
            id: s.start, kind: s.kind, start: t0, end: t1,
            vertical: abs(p[s.end].alt - p[s.start].alt),
            distance: dist, maxSpeed: vmax,
            avgSpeed: moving > 0 ? dist / moving : 0, movingTime: moving,
            turns: mine.count,
            turnsPerMinute: moving > 0 ? Double(mine.count) / moving * 60 : 0,
            maxEdge: edges.max(),
            avgEdge: edges.isEmpty ? nil : edges.reduce(0, +) / Double(edges.count),
            maxG: mine.compactMap(\.maxG).max(), score: Score(mine))
    }

    static func allStats(_ p: [TrackPoint], _ turns: [Turn]) -> [SegmentStats] {
        segments(p).map { stats($0, p, turns) }
    }

    static func summary(_ s: SkiSession) -> SessionSummary {
        let d = allStats(s.points, s.turns).filter { $0.kind == .descent }
        return SessionSummary(
            id: s.id, start: s.start, end: s.end, runs: d.count,
            descentVertical: d.reduce(0) { $0 + $1.vertical },
            descentDistance: d.reduce(0) { $0 + $1.distance },
            maxSpeed: d.map(\.maxSpeed).max() ?? 0,
            turns: d.reduce(0) { $0 + $1.turns },
            maxEdge: d.compactMap(\.maxEdge).max(),
            score: Score(s.turns.filter { t in d.contains { t.t >= $0.start && t.t <= $0.end } })?.total)
    }

    static func gpx(_ s: SkiSession) -> String {
        let f = ISO8601DateFormatter()
        var out = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="Carve" xmlns="http://www.topografix.com/GPX/1/1">
        <trk><name>Sciata \(f.string(from: s.start))</name><trkseg>

        """
        for p in s.points {
            out += "<trkpt lat=\"\(p.lat)\" lon=\"\(p.lon)\"><ele>\((p.alt * 10).rounded() / 10)</ele><time>\(f.string(from: p.t))</time></trkpt>\n"
        }
        return out + "</trkseg></trk></gpx>\n"
    }
}
