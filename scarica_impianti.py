"""Scarica gli impianti d'Italia da OpenStreetMap e li mette dentro l'app."""
import json, pathlib, re, sys, time, urllib.parse, urllib.request

root = pathlib.Path(__file__).parent
src = (root / "Sources/Core/Lifts.swift").read_text(encoding="utf-8")
query = re.search(r'static let query = """\n(.*?)\n    """', src, re.S).group(1).replace("\\\n", "")
out = root / "Sources/Resources/impianti.json"

SERVER = ["https://overpass-api.de/api/interpreter",
          "https://overpass.kumi.systems/api/interpreter",
          "https://overpass.private.coffee/api/interpreter"]
for url in SERVER * 3:
    try:
        req = urllib.request.Request(url, urllib.parse.urlencode({"data": query}).encode(),
                                     {"User-Agent": "Carve/1.0 (app personale)"})
        raw = urllib.request.urlopen(req, timeout=280).read()
        n = sum("aerialway" in e.get("tags", {}) for e in json.loads(raw)["elements"])
        if n < 500:
            raise ValueError(f"solo {n} impianti, risposta incompleta")
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_bytes(raw)
        print(f"{n} impianti, {len(raw) // 1024} KB")
        sys.exit(0)
    except Exception as e:
        print("Tentativo fallito:", url, e, flush=True)
        time.sleep(20)
sys.exit("Impianti non scaricati: l'app li prenderà da internet al primo avvio.")
