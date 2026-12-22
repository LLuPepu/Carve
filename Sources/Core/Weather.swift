import Foundation

/// Previsioni di Open-Meteo per un punto.
struct Weather: Decodable {
    struct Current: Decodable { let temperature_2m: Double?; let weather_code: Int?; let wind_gusts_10m: Double? }
    struct Hourly: Decodable { let time: [String]; let snow_depth: [Double?] }
    struct Daily: Decodable {
        let time: [String]; let weather_code: [Int?]
        let temperature_2m_min: [Double?]; let temperature_2m_max: [Double?]
        let snowfall_sum: [Double?]; let wind_gusts_10m_max: [Double?]
    }
    struct Day: Identifiable { let id: String; let code: Int?; let low: Double?; let high: Double?; let snow: Double?; let gust: Double? }
    let elevation: Double
    let current: Current
    let hourly: Hourly
    let daily: Daily

    /// Neve al suolo stimata, in cm: primo valore disponibile di oggi.
    var snowDepth: Double? { hourly.snow_depth.compactMap { $0 }.first.map { $0 * 100 } }
    var days: [Day] {
        daily.time.indices.map { i in
            func v<T>(_ a: [T?]) -> T? { i < a.count ? a[i] : nil }
            return Day(id: daily.time[i], code: v(daily.weather_code), low: v(daily.temperature_2m_min),
                       high: v(daily.temperature_2m_max), snow: v(daily.snowfall_sum), gust: v(daily.wind_gusts_10m_max))
        }
    }

    static func url(_ c: Coord) -> URL {
        var u = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        u.queryItems = [
            .init(name: "latitude", value: String(format: "%.4f", c.lat)), .init(name: "longitude", value: String(format: "%.4f", c.lon)),
            .init(name: "current", value: "temperature_2m,weather_code,wind_gusts_10m"),
            .init(name: "hourly", value: "snow_depth"),
            .init(name: "daily", value: "weather_code,temperature_2m_min,temperature_2m_max,snowfall_sum,wind_gusts_10m_max"),
            .init(name: "forecast_days", value: "4"), .init(name: "timezone", value: "Europe/Rome")]
        return u.url!
    }

    static func describe(_ code: Int?) -> (text: String, icon: String) {
        switch code ?? -1 {
        case 0, 1: return ("Sereno", "sun.max.fill")
        case 2: return ("Poco nuvoloso", "cloud.sun.fill")
        case 3: return ("Coperto", "cloud.fill")
        case 45, 48: return ("Nebbia", "cloud.fog.fill")
        case 51...67, 80...82: return ("Pioggia", "cloud.rain.fill")
        case 71...77, 85, 86: return ("Neve", "cloud.snow.fill")
        case 95...99: return ("Temporale", "cloud.bolt.fill")
        default: return ("–", "cloud")
        }
    }
}

/// Pendenza di una pista dalle quote del terreno (griglia di circa 90 m: valori smussati).
struct SlopeProfile {
    struct P: Identifiable { let id: Int; let distance: Double; let altitude: Double }
    let points: [P]
    let drop: Double
    let average: Double
    let steepest: Double

    static func samples(_ c: [Coord], step: Double = 90) -> [(Coord, Double)] {
        var cum = [0.0]
        for (a, b) in zip(c, c.dropFirst()) { cum.append(cum.last! + Geo.distance(a.lat, a.lon, b.lat, b.lon)) }
        let total = cum.last!, n = max(2, min(100, Int(total / step) + 1))
        var j = 1
        return (0..<n).map { i in
            let d = total * Double(i) / Double(n - 1)
            while j < c.count - 1, cum[j] < d { j += 1 }
            let span = cum[j] - cum[j - 1], f = span > 0 ? (d - cum[j - 1]) / span : 0
            return (Coord(lat: c[j - 1].lat + (c[j].lat - c[j - 1].lat) * f, lon: c[j - 1].lon + (c[j].lon - c[j - 1].lon) * f), d)
        }
    }

    init?(samples s: [(Coord, Double)], elevations e: [Double]) {
        guard s.count == e.count, s.count > 1, let total = s.last?.1, total > 0 else { return nil }
        points = s.indices.map { P(id: $0, distance: s[$0].1, altitude: e[$0]) }
        drop = abs(e[0] - e[e.count - 1])
        average = drop / total * 100
        // Pendenza massima su almeno 150 m, perché la griglia è grossolana.
        var m = average, i = 0
        for k in s.indices {
            while i + 1 < k, s[k].1 - s[i + 1].1 >= 150 { i += 1 }
            let d = s[k].1 - s[i].1
            if d >= 150 { m = max(m, abs(e[k] - e[i]) / d * 100) }
        }
        steepest = m
    }

    static func url(_ s: [(Coord, Double)]) -> URL {
        var u = URLComponents(string: "https://api.open-meteo.com/v1/elevation")!
        u.queryItems = [.init(name: "latitude", value: s.map { String(format: "%.5f", $0.0.lat) }.joined(separator: ",")),
                        .init(name: "longitude", value: s.map { String(format: "%.5f", $0.0.lon) }.joined(separator: ","))]
        return u.url!
    }
    struct Response: Decodable { let elevation: [Double] }
}
