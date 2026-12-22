import Foundation

struct RouteStep: Identifiable, Equatable {
    enum Kind: Equatable { case lift, piste, link }
    let id: Int
    let kind: Kind
    let title: String
    let level: Int
    var coords: [Coord]
    var length: Double
}

/// Percorso sugli sci: piste solo in discesa, impianti dalla partenza all'arrivo.
/// Si basa sul verso con cui le linee sono disegnate in OpenStreetMap.
struct Router {
    private struct Edge { let to: Int; let cost: Double; let way: Int }
    private struct Way { let kind: RouteStep.Kind; let title: String; let level: Int }
    private struct Key: Hashable { let a: Int; let b: Int }

    private var nodes: [Coord] = []
    private var edges: [[Edge]] = []
    private var ways: [Way] = []
    private var index: [Key: Int] = [:]
    private var grid: [Key: [Int]] = [:]
    private static let cell = 0.001

    static func route(from a: Coord, to b: Coord, data: LiftData, maxLevel: Int) -> [RouteStep]? {
        let pad = 0.12
        let la = (min(a.lat, b.lat) - pad)...(max(a.lat, b.lat) + pad)
        let lo = (min(a.lon, b.lon) - pad)...(max(a.lon, b.lon) + pad)
        func near(_ c: Coord) -> Bool { la.contains(c.lat) && lo.contains(c.lon) }
        var r = Router()
        r.build(lifts: data.lifts.filter { near($0.center) }, pistes: data.pistes.filter { $0.level <= maxLevel && near($0.center) })
        return r.find(a, b)
    }

    private static func key(_ c: Coord) -> Key { Key(a: Int((c.lat / cell).rounded(.down)), b: Int((c.lon / cell).rounded(.down))) }

    private mutating func node(_ c: Coord) -> Int {
        let k = Key(a: Int((c.lat * 1e6).rounded()), b: Int((c.lon * 1e6).rounded()))
        if let i = index[k] { return i }
        nodes.append(c); edges.append([])
        index[k] = nodes.count - 1
        grid[Self.key(c), default: []].append(nodes.count - 1)
        return nodes.count - 1
    }

    private func dist(_ a: Coord, _ b: Coord) -> Double { Geo.distance(a.lat, a.lon, b.lat, b.lon) }

    private func around(_ c: Coord, _ radius: Double) -> [(Int, Double)] {
        let n = Int((radius / 70).rounded(.up)), k = Self.key(c)
        var out: [(Int, Double)] = []
        for x in -n...n { for y in -n...n {
            for i in grid[Key(a: k.a + x, b: k.b + y)] ?? [] {
                let d = dist(nodes[i], c)
                if d <= radius { out.append((i, d)) }
            }
        } }
        return out
    }

    private mutating func build(lifts: [Lift], pistes: [Piste]) {
        ways = [Way(kind: .link, title: "Collegamento", level: 0)]
        var ends = Set<Int>()
        for p in pistes {
            ways.append(Way(kind: .piste, title: p.title, level: p.level))
            let ids = p.coords.map { node($0) }
            for (x, y) in zip(ids, ids.dropFirst()) where x != y {
                edges[x].append(Edge(to: y, cost: dist(nodes[x], nodes[y]) / 7, way: ways.count - 1))
            }
            ends.insert(ids[0]); ends.insert(ids[ids.count - 1])
        }
        for l in lifts {
            ways.append(Way(kind: .lift, title: "\(l.typeName)\(l.name.map { " " + $0 } ?? "")", level: 0))
            let x = node(l.coords[0]), y = node(l.coords[l.coords.count - 1])
            let cabin = ["cable_car", "gondola", "mixed_lift"].contains(l.type)
            let cost = dist(nodes[x], nodes[y]) / (cabin ? 5 : 3) + 180
            edges[x].append(Edge(to: y, cost: cost, way: ways.count - 1))
            if cabin { edges[y].append(Edge(to: x, cost: cost + 300, way: ways.count - 1)) }
            ends.insert(x); ends.insert(y)
        }
        // Brevi tratti fra stazioni e piste che sulla mappa non si toccano.
        for e in ends {
            for (i, d) in around(nodes[e], 80) where i != e {
                edges[e].append(Edge(to: i, cost: d + 5, way: 0))
                edges[i].append(Edge(to: e, cost: d + 5, way: 0))
            }
        }
    }

    private func find(_ a: Coord, _ b: Coord) -> [RouteStep]? {
        let starts = around(a, 300), goals = Dictionary(around(b, 300), uniquingKeysWith: min)
        guard !starts.isEmpty, !goals.isEmpty else { return nil }
        var best = [Double](repeating: .infinity, count: nodes.count)
        var from = [(Int, Int)?](repeating: nil, count: nodes.count)
        var heap = Heap()
        for (i, d) in starts { best[i] = d * 2; heap.push(d * 2, i) }
        var end: Int?, endCost = Double.infinity
        while let (c, i) = heap.pop() {
            if c >= endCost { break }
            if c > best[i] { continue }
            if let g = goals[i], c + g * 2 < endCost { endCost = c + g * 2; end = i }
            for e in edges[i] where c + e.cost < best[e.to] {
                best[e.to] = c + e.cost
                from[e.to] = (i, e.way)
                heap.push(c + e.cost, e.to)
            }
        }
        guard var i = end else { return nil }
        var path: [(Int, Int, Int)] = []
        while let (p, w) = from[i] { path.append((p, i, w)); i = p }
        var steps: [RouteStep] = []
        for (x, y, w) in path.reversed() {
            let d = dist(nodes[x], nodes[y]), way = ways[w]
            if let l = steps.last, l.title == way.title, l.kind == way.kind, way.kind != .lift {
                steps[steps.count - 1].coords.append(nodes[y])
                steps[steps.count - 1].length += d
            } else {
                steps.append(RouteStep(id: steps.count, kind: way.kind, title: way.title, level: way.level, coords: [nodes[x], nodes[y]], length: d))
            }
        }
        return steps
    }

    private struct Heap {
        var v: [(Double, Int)] = []
        mutating func push(_ c: Double, _ i: Int) {
            v.append((c, i)); var k = v.count - 1
            while k > 0, v[k].0 < v[(k - 1) / 2].0 { v.swapAt(k, (k - 1) / 2); k = (k - 1) / 2 }
        }
        mutating func pop() -> (Double, Int)? {
            guard let top = v.first else { return nil }
            let last = v.removeLast()
            if !v.isEmpty {
                v[0] = last; var k = 0
                while true {
                    var m = k
                    for c in [2 * k + 1, 2 * k + 2] where c < v.count && v[c].0 < v[m].0 { m = c }
                    if m == k { break }
                    v.swapAt(k, m); k = m
                }
            }
            return top
        }
    }
}
