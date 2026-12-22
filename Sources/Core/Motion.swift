import Foundation

struct Vec3: Codable, Equatable {
    var x, y, z: Double
    static func + (a: Vec3, b: Vec3) -> Vec3 { Vec3(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z) }
    static func - (a: Vec3, b: Vec3) -> Vec3 { Vec3(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z) }
    static func * (a: Vec3, k: Double) -> Vec3 { Vec3(x: a.x * k, y: a.y * k, z: a.z * k) }
    func dot(_ b: Vec3) -> Double { x * b.x + y * b.y + z * b.z }
    var length: Double { dot(self).squareRoot() }
    var unit: Vec3 { length > 0 ? self * (1 / length) : self }
}

/// La AirPod può essere fissata allo scarpone in qualsiasi verso: due pose da fermo
/// (scarpone dritto, poi inclinato di lato) bastano a capire com'è orientata.
struct BootCalibration: Codable, Equatable {
    let neutral: Vec3
    let lateral: Vec3

    /// Nil se le due pose sono troppo simili (meno di 10°).
    init?(flat: Vec3, tilted: Vec3) {
        let n = flat.unit, t = tilted.unit
        let side = t - n * t.dot(n)
        guard t.dot(n) > 0, side.length > sin(10 * Double.pi / 180) else { return nil }
        neutral = n
        lateral = side.unit
    }

    /// Inclinazione laterale in gradi. Positiva dal lato usato in calibrazione.
    func edge(gravity: Vec3) -> Double {
        asin(max(-1, min(1, gravity.unit.dot(lateral)))) * 180 / .pi
    }
}

/// Conta le curve guardando la rotazione attorno alla verticale. Non dipende da
/// come è montato il sensore: ogni cambio stabile di verso chiude una curva.
struct TurnDetector {
    var threshold = 0.30        // rad/s
    var smoothing = 0.25        // s
    var edgeSmoothing = 0.06    // s: poco, per non tagliare i picchi
    var holdTime = 0.20         // s
    var minDuration = 0.4       // s

    private var last: TimeInterval?
    private var yaw = 0.0
    private var edge: Double?
    private var side = 0
    private var sideStart = 0.0
    private var candidateStart: TimeInterval?
    private var maxEdge: Double?
    private var force: Double?
    private var maxG: Double?

    init() {}

    struct Result: Equatable { var duration: Double; var isLeft: Bool; var maxEdge: Double?; var maxG: Double? }

    static func yawRate(rotation: Vec3, gravity: Vec3) -> Double { -rotation.dot(gravity.unit) }

    mutating func reset() {
        last = nil; yaw = 0; edge = nil; side = 0; candidateStart = nil; maxEdge = nil
        force = nil; maxG = nil
    }

    mutating func process(t: TimeInterval, yawRate: Double, edge newEdge: Double?, g: Double? = nil) -> Result? {
        guard let prev = last, t > prev, t - prev < 1 else {
            reset(); last = t
            return nil
        }
        last = t
        let dt = t - prev, k = dt / (smoothing + dt)
        yaw += k * (yawRate - yaw)
        if let e = newEdge {
            edge = edge.map { $0 + dt / (edgeSmoothing + dt) * (e - $0) } ?? e
            maxEdge = max(maxEdge ?? 0, abs(edge!))
        }
        // Filtro di 0,2 s: restano le forze di curva, non le vibrazioni.
        if let g {
            force = force.map { $0 + dt / (0.2 + dt) * (g - $0) } ?? g
            maxG = max(maxG ?? 0, force!)
        }
        let now = yaw > threshold ? 1 : (yaw < -threshold ? -1 : 0)
        guard now != 0, now != side else { candidateStart = nil; return nil }
        guard let c = candidateStart else { candidateStart = t; return nil }
        guard t - c >= holdTime else { return nil }

        let result = side != 0 && c - sideStart >= minDuration
            ? Result(duration: c - sideStart, isLeft: side > 0, maxEdge: maxEdge, maxG: maxG) : nil
        side = now; sideStart = c; candidateStart = nil
        maxEdge = edge.map(abs)
        maxG = force
        return result
    }
}
