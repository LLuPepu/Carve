import Foundation

struct Coord: Equatable { var lat: Double; var lon: Double }

struct Lift: Identifiable {
    let id: Int
    let name: String?
    let type: String
    let coords: [Coord]
    let center: Coord

    var typeName: String {
        switch type {
        case "cable_car": return "Funivia"
        case "gondola": return "Cabinovia"
        case "mixed_lift": return "Telemix"
        case "chair_lift": return "Seggiovia"
        case "magic_carpet": return "Tapis roulant"
        case "rope_tow": return "Manovia"
        default: return "Skilift"
        }
    }
    var title: String { name ?? typeName }
}

struct Resort: Identifiable {
    let id: String
    let name: String
    let center: Coord
}

struct Piste: Identifiable {
    let id: Int
    let name: String?
    let difficulty: String
    let coords: [Coord]
    var center: Coord { coords[coords.count / 2] }
    var title: String { name.map { "Pista \($0)" } ?? "Pista \(difficultyName)" }

    /// 0 campo scuola, 1 blu, 2 rossa, 3 nera o fuoripista. Senza indicazione vale rossa.
    var level: Int {
        switch difficulty {
        case "novice": return 0
        case "easy": return 1
        case "advanced", "expert", "freeride", "extreme": return 3
        default: return 2
        }
    }
    var difficultyName: String {
        switch difficulty {
        case "novice": return "campo scuola"
        case "easy": return "blu"
        case "intermediate": return "rossa"
        case "advanced", "expert": return "nera"
        case "freeride", "extreme": return "fuoripista"
        default: return "senza difficoltà indicata"
        }
    }
    var length: Double { zip(coords, coords.dropFirst()).reduce(0) { $0 + Geo.distance($1.0.lat, $1.0.lon, $1.1.lat, $1.1.lon) } }
}

struct LiftData {
    var lifts: [Lift] = []
    var pistes: [Piste] = []
    var huts: [Resort] = []
    var resorts: [Resort] = []

    static let query = """
    [out:json][timeout:240];area["ISO3166-1"="IT"][admin_level=2]->.it;\
    (way["aerialway"~"^(cable_car|gondola|mixed_lift|chair_lift|drag_lift|t-bar|j-bar|platter|rope_tow|magic_carpet)$"](area.it);\
    way["piste:type"="downhill"]["area"!="yes"](area.it););out geom;\
    nwr["tourism"="alpine_hut"]["name"](area.it);out center;\
    (nwr["landuse"="winter_sports"]["name"](area.it);relation["site"="piste"]["name"](area.it););out center;
    """

    private struct Raw: Decodable {
        struct P: Decodable { let lat: Double; let lon: Double }
        struct El: Decodable {
            let type: String
            let id: Int
            let lat: Double?
            let lon: Double?
            let center: P?
            let geometry: [P?]?
            let tags: [String: String]?
        }
        let elements: [El]
    }

    /// Legge la risposta JSON di Overpass (OpenStreetMap).
    static func parse(_ data: Data) throws -> LiftData {
        let raw = try JSONDecoder().decode(Raw.self, from: data)
        var out = LiftData()
        var seen = Set<String>()
        for e in raw.elements {
            let tags = e.tags ?? [:]
            if e.type == "way", let type = tags["aerialway"] {
                let c = (e.geometry ?? []).compactMap { $0 }.map { Coord(lat: $0.lat, lon: $0.lon) }
                guard let a = c.first, let b = c.last, c.count > 1 else { continue }
                out.lifts.append(Lift(
                    id: e.id, name: tags["name"], type: type, coords: c,
                    center: Coord(lat: (a.lat + b.lat) / 2, lon: (a.lon + b.lon) / 2)))
            } else if e.type == "way", tags["piste:type"] == "downhill" {
                let c = (e.geometry ?? []).compactMap { $0 }.map { Coord(lat: $0.lat, lon: $0.lon) }
                // I tracciati chiusi sono superfici, non linee di discesa.
                guard c.count > 1, c.first != c.last else { continue }
                out.pistes.append(Piste(
                    id: e.id, name: tags["piste:name"] ?? tags["name"] ?? tags["piste:ref"] ?? tags["ref"],
                    difficulty: tags["piste:difficulty"] ?? "", coords: c))
            } else if tags["tourism"] == "alpine_hut", let name = tags["name"],
                      let lat = e.center?.lat ?? e.lat, let lon = e.center?.lon ?? e.lon {
                out.huts.append(Resort(id: "\(e.type)\(e.id)", name: name, center: Coord(lat: lat, lon: lon)))
            } else if let name = tags["name"],
                      let lat = e.center?.lat ?? e.lat, let lon = e.center?.lon ?? e.lon,
                      seen.insert(name.lowercased()).inserted {
                out.resorts.append(Resort(id: "\(e.type)\(e.id)", name: name, center: Coord(lat: lat, lon: lon)))
            }
        }
        out.resorts.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        out.huts.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return out
    }

    /// L'impianto usato per una risalita: parte e arriva vicino alle due stazioni.
    func match(from a: Coord, to b: Coord, tolerance: Double = 250) -> Lift? {
        func d(_ p: Coord, _ q: Coord) -> Double { Geo.distance(p.lat, p.lon, q.lat, q.lon) }
        var best: (Lift, Double)?
        for l in lifts {
            guard let s = l.coords.first, let e = l.coords.last,
                  abs(l.center.lat - a.lat) < 0.1, abs(l.center.lon - a.lon) < 0.1 else { continue }
            for (p, q) in [(s, e), (e, s)] {
                let x = d(a, p), y = d(b, q)
                if x < tolerance, y < tolerance, x + y < (best?.1 ?? .infinity) { best = (l, x + y) }
            }
        }
        return best?.0
    }
}
