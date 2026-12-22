import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Importa un percorso GPX (Garmin, Suunto, Coros, Polar...).
final class GPXReader: NSObject, XMLParserDelegate {
    private var points: [TrackPoint] = []
    private var lat: Double?, lon: Double?, ele: Double?, time: Date?
    private var text = ""
    private let plain = ISO8601DateFormatter()
    private let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static func read(_ data: Data) -> SkiSession? {
        let r = GPXReader(), x = XMLParser(data: data)
        x.delegate = r
        guard x.parse(), r.points.count > 10 else { return nil }
        var p = r.points.sorted { $0.t < $1.t }
        for i in 1..<p.count {
            let dt = p[i].t.timeIntervalSince(p[i - 1].t)
            p[i].speed = dt > 0 ? Geo.distance(p[i - 1].lat, p[i - 1].lon, p[i].lat, p[i].lon) / dt : p[i - 1].speed
        }
        return SkiSession(id: UUID(), start: p[0].t, end: p[p.count - 1].t, points: p, turns: [], airPodsShare: 0)
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
        text = ""
        if name == "trkpt" { lat = a["lat"].flatMap(Double.init); lon = a["lon"].flatMap(Double.init); ele = nil; time = nil }
    }
    func parser(_ parser: XMLParser, foundCharacters s: String) { text += s }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let v = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch name {
        case "ele": ele = Double(v)
        case "time": time = plain.date(from: v) ?? fractional.date(from: v)
        case "trkpt":
            if let lat, let lon, let ele, let time { points.append(TrackPoint(t: time, lat: lat, lon: lon, alt: ele, speed: 0)) }
        default: break
        }
    }
}
