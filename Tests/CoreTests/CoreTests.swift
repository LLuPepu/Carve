import XCTest
@testable import Core

final class CoreTests: XCTestCase {
    /// Giornata finta: 3 risalite in seggiovia da 300 m e 3 discese, con rumore e soste.
    func day() -> [TrackPoint] {
        var p: [TrackPoint] = [], t = Date(timeIntervalSince1970: 1_800_000_000)
        var lat = 46.47, alt = 1500.0, seed: UInt64 = 7
        func noise(_ a: Double) -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return (Double(seed >> 33) / Double(1 << 31) * 2 - 1) * a
        }
        func add(_ v: Double, _ dAlt: Double, _ n: Int, dir: Double) {
            for _ in 0..<n {
                t += 1; alt += dAlt; lat += dir * v / 111_195
                p.append(TrackPoint(t: t, lat: lat, lon: 11.77, alt: alt + noise(1.5), speed: v))
            }
        }
        for _ in 0..<3 {
            add(0, 0, 120, dir: 0)        // coda
            add(2.5, 0.75, 400, dir: 1)   // seggiovia: 1000 m, +300 m
            add(0, 0, 60, dir: 0)         // sosta in cima
            add(10, -3, 100, dir: -1)     // discesa: 1000 m, -300 m
        }
        return p
    }

    func testRunsAndLifts() {
        let s = Analysis.allStats(day(), [])
        XCTAssertEqual(s.map(\.kind), [.ascent, .descent, .ascent, .descent, .ascent, .descent])
        for x in s {
            XCTAssertEqual(x.vertical, 300, accuracy: 5)
            XCTAssertEqual(x.distance, 1000, accuracy: 20)
        }
        for x in s where x.kind == .descent {
            XCTAssertEqual(x.avgSpeed, 10, accuracy: 0.3)
            XCTAssertEqual(x.maxSpeed, 10, accuracy: 0.01)
        }
    }

    func testSpeedSpikeIsIgnored() {
        var p = day()
        p[620].speed = 60
        XCTAssertEqual(Analysis.allStats(p, []).map(\.maxSpeed).max()!, 10, accuracy: 0.01)
    }

    func testEmptyAndFlat() {
        XCTAssertTrue(Analysis.allStats([], []).isEmpty)
        XCTAssertTrue(Analysis.allStats(Array(day().prefix(100)), []).isEmpty)
    }

    /// 20 curve alternate da `period` secondi, sensore montato storto, con vibrazioni.
    func simulate(period: Double, hz: Double) -> [TurnDetector.Result] {
        let g = Vec3(x: 0.36, y: -0.48, z: 0.8), up = g * -1
        var d = TurnDetector(), out: [TurnDetector.Result] = []
        for i in 0..<Int(20 * period * hz) {
            let t = Double(i) / hz
            let yaw = 1.2 * sin(Double.pi * t / period)
            let shake = 0.5 * sin(2 * Double.pi * 11 * t)
            let r = up * (yaw + shake)
            let e = 40 * sin(Double.pi * t / period)
            if let x = d.process(t: t, yawRate: TurnDetector.yawRate(rotation: r, gravity: g), edge: e) { out.append(x) }
        }
        return out
    }

    func testTurnCount() {
        for (period, hz) in [(1.0, 25.0), (1.5, 25.0), (3.0, 25.0), (1.5, 100.0)] {
            let r = simulate(period: period, hz: hz)
            // L'ultima curva resta aperta: ne risultano 19 su 20.
            XCTAssertEqual(r.count, 19, "periodo \(period)")
            XCTAssertTrue(r[0].isLeft); XCTAssertFalse(r[1].isLeft)
            XCTAssertEqual(r[5].duration, period, accuracy: 0.15)
        }
        XCTAssertEqual(simulate(period: 3, hz: 25)[5].maxEdge!, 40, accuracy: 3)
        XCTAssertEqual(simulate(period: 1, hz: 25)[5].maxEdge!, 40, accuracy: 3)
    }

    func testStraightLineHasNoTurns() {
        var d = TurnDetector()
        for i in 0..<2000 {
            let t = Double(i) / 25
            XCTAssertNil(d.process(t: t, yawRate: 0.8 * sin(2 * .pi * 9 * t), edge: nil))
        }
    }

    func testCalibration() {
        // Sensore ruotato a caso: base ortonormale (giù, lato, avanti).
        let down = Vec3(x: 0.36, y: -0.48, z: 0.8), side = Vec3(x: 0.8, y: 0.6, z: 0)
        let fwd = Vec3(x: 0.48, y: -0.64, z: -0.6)
        func tilt(_ a: Double, _ b: Double) -> Vec3 {
            let r = Double.pi / 180
            return down * (cos(a * r) * cos(b * r)) + side * sin(a * r) + fwd * (cos(a * r) * sin(b * r))
        }
        let c = BootCalibration(flat: tilt(0, 0), tilted: tilt(30, 0))!
        XCTAssertEqual(c.edge(gravity: tilt(45, 0)), 45, accuracy: 0.01)
        XCTAssertEqual(c.edge(gravity: tilt(-20, 0)), -20, accuracy: 0.01)
        // La pendenza in avanti non sporca la misura laterale.
        XCTAssertEqual(c.edge(gravity: tilt(35, 20)), 35, accuracy: 0.01)
        XCTAssertNil(BootCalibration(flat: tilt(0, 0), tilted: tilt(4, 0)))
    }

    func testParseAndMatch() throws {
        let j = """
        {"elements":[
        {"type":"way","id":1,"bounds":{"minlat":1},"nodes":[1,2],"geometry":[{"lat":46.47,"lon":11.77},{"lat":46.479,"lon":11.77}],"tags":{"aerialway":"chair_lift","name":"Prova"}},
        {"type":"way","id":2,"geometry":[{"lat":46.47,"lon":11.79},null,{"lat":46.479,"lon":11.79}],"tags":{"aerialway":"platter"}},
        {"type":"relation","id":3,"center":{"lat":46.4,"lon":11.7},"tags":{"site":"piste","name":"Zona A"}},
        {"type":"way","id":4,"center":{"lat":46.4,"lon":11.7},"tags":{"landuse":"winter_sports","name":"zona a"}}]}
        """
        let d = try LiftData.parse(Data(j.utf8))
        XCTAssertEqual(d.lifts.count, 2); XCTAssertEqual(d.resorts.count, 1)
        XCTAssertEqual(d.lifts[1].typeName, "Skilift")
        let p = day(), s = Analysis.segments(p)[0]
        let m = d.match(from: Coord(lat: p[s.start].lat, lon: p[s.start].lon), to: Coord(lat: p[s.end].lat, lon: p[s.end].lon))
        XCTAssertEqual(m?.name, "Prova")
        XCTAssertNil(d.match(from: Coord(lat: 45, lon: 9), to: Coord(lat: 45.01, lon: 9)))
    }

    func testRoundTripAndGPX() throws {
        let p = day()
        let s = SkiSession(id: UUID(), start: p[0].t, end: p.last!.t, points: p, turns: [], airPodsShare: 0)
        let b = try JSONDecoder().decode(SkiSession.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(b.points, p)
        XCTAssertEqual(Analysis.summary(b).runs, 3)
        XCTAssertEqual(Analysis.gpx(s).components(separatedBy: "<trkpt").count - 1, p.count)
    }

    func turns(_ l: Double, _ r: Double, edge: Double?, n: Int = 20) -> [Turn] {
        var out: [Turn] = []
        for i in 0..<n {
            let left = i % 2 == 0
            out.append(Turn(t: Date(timeIntervalSince1970: Double(i)), duration: left ? l : r, isLeft: left, maxEdge: edge, maxG: 1.5))
        }
        return out
    }

    func testScore() {
        XCTAssertNil(Score(turns(1, 1, edge: 30, n: 7)))
        let even = Score(turns(1.5, 1.5, edge: 40))!, odd = Score(turns(1, 2, edge: 40))!
        XCTAssertGreaterThan(even.total, odd.total)
        XCTAssertTrue(odd.tip.contains("sinistra"), odd.tip)
        XCTAssertEqual(Score(turns(1, 1, edge: nil))!.parts.count, 3)
        XCTAssertTrue((0...100).contains(odd.total))
    }

    func testForceIgnoresVibration() {
        var d = TurnDetector(), out: [TurnDetector.Result] = []
        for i in 0..<1000 {
            let t = Double(i) / 50, w = Double.pi * t / 1.5
            let shake: Double = 0.5 * sin(94.2478 * t)
            let g: Double = 1.0 + 0.6 * abs(sin(w)) + shake
            if let r = d.process(t: t, yawRate: 1.2 * sin(w), edge: nil, g: g) { out.append(r) }
        }
        XCTAssertEqual(out[5].maxG!, 1.6, accuracy: 0.12)
    }

    func testGPXImport() throws {
        let p = day()
        let s = SkiSession(id: UUID(), start: p[0].t, end: p.last!.t, points: p, turns: [], airPodsShare: 0)
        let b = try XCTUnwrap(GPXReader.read(Data(Analysis.gpx(s).utf8)))
        let sum = Analysis.summary(b)
        XCTAssertEqual(sum.runs, 3)
        XCTAssertEqual(sum.descentVertical, 900, accuracy: 15)
        XCTAssertEqual(sum.maxSpeed, 10, accuracy: 0.5)
        XCTAssertNil(GPXReader.read(Data("ciao".utf8)))
    }

    func resort() -> LiftData {
        func c(_ x: Double, _ y: Double) -> Coord { Coord(lat: 46.5 + y / 111_195, lon: 11.8 + x / (111_195 * cos(46.5 * .pi / 180))) }
        func lift(_ id: Int, _ a: Coord, _ b: Coord) -> Lift { Lift(id: id, name: "L\(id)", type: "chair_lift", coords: [a, b], center: a) }
        var d = LiftData()
        // Valle A (0,0) -> cima (0,1000); nera diretta e rossa più lunga verso valle B (2000,0).
        d.lifts = [lift(1, c(0, 0), c(0, 1000)), lift(2, c(2000, 0), c(2000, 1000))]
        d.pistes = [
            Piste(id: 10, name: "nera", difficulty: "advanced", coords: [c(30, 1000), c(1000, 500), c(1970, 0)]),
            Piste(id: 11, name: "rossa", difficulty: "intermediate", coords: [c(0, 1030), c(1500, 1200), c(2000, 40)]),
            Piste(id: 12, name: "ritorno", difficulty: "easy", coords: [c(2000, 1000), c(1000, 1500), c(0, 20)])]
        return d
    }

    func testRouting() throws {
        let d = resort(), a = d.lifts[0].coords[0], b = d.lifts[1].coords[0]
        func names(_ level: Int, _ x: Coord, _ y: Coord) -> [String]? {
            Router.route(from: x, to: y, data: d, maxLevel: level)?.filter { $0.kind != .link }.map(\.title)
        }
        XCTAssertEqual(names(3, a, b), ["Seggiovia L1", "Pista nera"])
        XCTAssertEqual(names(2, a, b), ["Seggiovia L1", "Pista rossa"])
        // Con sole blu non si può andare; e le piste non si percorrono in salita.
        XCTAssertNil(names(1, a, b))
        XCTAssertEqual(names(2, b, a), ["Seggiovia L2", "Pista ritorno"])
        XCTAssertNil(names(3, a, Coord(lat: 46.55, lon: 11.9)))
    }

    func testParsePistesHuts() throws {
        let j = """
        {"elements":[
        {"type":"way","id":1,"geometry":[{"lat":46.47,"lon":11.77},{"lat":46.46,"lon":11.77}],"tags":{"piste:type":"downhill","piste:difficulty":"easy","ref":"7"}},
        {"type":"way","id":2,"geometry":[{"lat":46.47,"lon":11.77},{"lat":46.46,"lon":11.77},{"lat":46.47,"lon":11.77}],"tags":{"piste:type":"downhill"}},
        {"type":"node","id":3,"lat":46.4,"lon":11.7,"tags":{"tourism":"alpine_hut","name":"Rifugio X"}}]}
        """
        let d = try LiftData.parse(Data(j.utf8))
        XCTAssertEqual(d.pistes.count, 1); XCTAssertEqual(d.pistes[0].title, "Pista 7"); XCTAssertEqual(d.pistes[0].level, 1)
        XCTAssertEqual(d.huts.count, 1); XCTAssertEqual(d.resorts.count, 0)
    }

    func testSlopeAndWeather() throws {
        let c = [Coord(lat: 46.5, lon: 11.8), Coord(lat: 46.51, lon: 11.8)]
        let s = SlopeProfile.samples(c)
        XCTAssertEqual(s.last!.1, 1112, accuracy: 2)
        let p = SlopeProfile(samples: s, elevations: s.map { 2000 - $0.1 * 0.3 })!
        XCTAssertEqual(p.average, 30, accuracy: 0.1); XCTAssertEqual(p.steepest, 30, accuracy: 0.1)
        let j = #"{"elevation":1500.0,"current":{"time":"x","temperature_2m":-3.2,"weather_code":71,"wind_gusts_10m":30},"hourly":{"time":["a","b"],"snow_depth":[null,0.45]},"daily":{"time":["2027-01-02"],"weather_code":[3],"temperature_2m_min":[-8],"temperature_2m_max":[null],"snowfall_sum":[4.2],"wind_gusts_10m_max":[40]}}"#
        let w = try JSONDecoder().decode(Weather.self, from: Data(j.utf8))
        XCTAssertEqual(w.snowDepth!, 45, accuracy: 0.01); XCTAssertEqual(w.days.count, 1); XCTAssertNil(w.days[0].high)
        XCTAssertTrue(Weather.url(c[0]).absoluteString.contains("latitude=46.5000"))
    }

    func testBigRouteIsFast() {
        var d = LiftData()
        for i in 0..<600 {
            let y = 46.5 + Double(i % 30) * 0.005, x = 11.8 + Double(i / 30) * 0.005
            d.pistes.append(Piste(id: i, name: "\(i)", difficulty: "easy", coords: (0..<40).map { Coord(lat: y - Double($0) * 0.00013, lon: x + Double($0) * 0.00013) }))
        }
        let t = Date()
        _ = Router.route(from: Coord(lat: 46.64, lon: 11.8), to: Coord(lat: 46.51, lon: 11.89), data: d, maxLevel: 3)
        XCTAssertLessThan(Date().timeIntervalSince(t), 15)
    }

    func testSeasonAndBadges() {
        func day(_ iso: String, _ v: Double) -> SessionSummary {
            let t = ISO8601DateFormatter().date(from: iso)!
            return SessionSummary(id: UUID(), start: t, end: t, runs: 10, descentVertical: v, descentDistance: 20_000, maxSpeed: 15, turns: 300, maxEdge: nil)
        }
        let s = [day("2026-12-28T10:00:00Z", 4000), day("2027-01-03T10:00:00Z", 5000)]
        XCTAssertEqual(s.map(\.season), ["2026/27", "2026/27"])
        XCTAssertEqual(day("2027-08-01T10:00:00Z", 0).season, "2027/28")
        let b = Badge.all(s)
        XCTAssertTrue(b[0].done); XCTAssertTrue(b[2].done); XCTAssertFalse(b[1].done)
        XCTAssertEqual(b[3].progress, 0.6, accuracy: 0.001)
        XCTAssertFalse(Badge.all([]).contains { $0.done })
    }
}
