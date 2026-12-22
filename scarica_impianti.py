"""Prepara piste, impianti, rifugi e comprensori d'Italia da mettere dentro l'app.

Usa l'archivio OpenStreetMap di Geofabrik: i server Overpass pubblici sono spesso sovraccarichi.
Il risultato ha lo stesso formato di Overpass, letto da Sources/Core/Lifts.swift.
"""
import json, pathlib, subprocess, sys
import xml.etree.ElementTree as ET

URL = "https://download.geofabrik.de/europe/italy-latest.osm.pbf"
LIFTS = "cable_car,gondola,mixed_lift,chair_lift,drag_lift,t-bar,j-bar,platter,rope_tow,magic_carpet"
KEEP = ("aerialway", "name", "piste:type", "piste:name", "piste:difficulty", "piste:ref", "ref", "tourism", "landuse", "site")


def convert(xml):
    """Trasforma l'estratto .osm negli elementi che l'app sa leggere."""
    nodes, ways, out = {}, {}, []

    def center(points):
        la, lo = [p[0] for p in points], [p[1] for p in points]
        return {"lat": round((min(la) + max(la)) / 2, 6), "lon": round((min(lo) + max(lo)) / 2, 6)}

    root = None
    for event, e in ET.iterparse(xml, events=("start", "end")):
        if root is None:
            root = e
        if event == "start" or e.tag not in ("node", "way", "relation"):
            continue
        i = int(e.get("id"))
        t = {x.get("k"): x.get("v") for x in e.findall("tag")}
        if e.tag == "node":
            points = [(float(e.get("lat")), float(e.get("lon")))]
            nodes[i] = points[0]
        elif e.tag == "way":
            points = ways[i] = [nodes[r] for r in (int(x.get("ref")) for x in e.findall("nd")) if r in nodes]
        else:
            points = []
            for m in e.findall("member"):
                r = int(m.get("ref"))
                points += ways.get(r, []) if m.get("type") == "way" else [nodes[r]] if r in nodes and m.get("type") == "node" else []
        line = e.tag == "way" and (t.get("aerialway") in LIFTS.split(",") or t.get("piste:type") == "downhill" and t.get("area") != "yes")
        place = "name" in t and (t.get("tourism") == "alpine_hut" or t.get("landuse") == "winter_sports"
                                 or e.tag == "relation" and t.get("site") == "piste")
        if points and (line or place):
            d = {"type": e.tag, "id": i, "tags": {k: t[k] for k in KEEP if k in t}}
            if line:
                d["geometry"] = [{"lat": round(a, 6), "lon": round(b, 6)} for a, b in points]
            else:
                d["center"] = center(points)
            out.append(d)
        root.clear()
    return out


def main():
    out = pathlib.Path(__file__).parent / "Sources/Resources/impianti.json"
    if out.exists():
        return print("Impianti già pronti")
    run = lambda *a: subprocess.run(a, check=True)
    run("brew", "install", "--quiet", "osmium-tool")
    run("curl", "-fsSL", "--retry", "4", "--retry-delay", "15", "-A", "Carve/1.0 (app personale)", "-o", "italia.osm.pbf", URL)
    run("osmium", "tags-filter", "--no-progress", "-O", "-o", "sci.osm", "italia.osm.pbf",
        "w/aerialway=" + LIFTS, "w/piste:type=downhill", "nwr/tourism=alpine_hut", "nwr/landuse=winter_sports", "r/site=piste")
    pathlib.Path("italia.osm.pbf").unlink()
    el = convert("sci.osm")
    pathlib.Path("sci.osm").unlink()
    n = lambda f: sum(f(e["tags"]) for e in el)
    lifts = n(lambda t: "aerialway" in t)
    print(lifts, "impianti,", n(lambda t: "piste:type" in t), "tratti di pista,", n(lambda t: t.get("tourism") == "alpine_hut"), "rifugi")
    if lifts < 500:
        sys.exit("Troppo pochi impianti: archivio incompleto")
    out.write_text(json.dumps({"elements": el}, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(out.stat().st_size // 1024, "KB")


if __name__ == "__main__":
    main()
