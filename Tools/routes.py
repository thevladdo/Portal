#!/usr/bin/env python3
"""Builds Data/Routes.geojson, the average-speed sections Portal recognises, from open sources only.

- MIT census: the Tutor, SICVe and Vergilius sections, with the kilometre points of both gates.
- OpenStreetMap: the carriageways, the milestones that turn a kilometre into a position, the mapped cameras and
  gantries the gates snap to, and the enforcement=average_speed relations for the roads the census does not place.
- MIMIT fuel-station register (IODL 2.0): kilometre points where OpenStreetMap has no milestones.

A section is "verified" when both gates sit on a mapped gantry or next to a milestone and its length matches the census.
Output © OpenStreetMap contributors, ODbL. Run from the repository root: python3 -I Tools/routes.py
"""
import bisect, csv, heapq, io, json, math, re, ssl, sys, time, urllib.parse, urllib.request
from collections import Counter, defaultdict

MIT = "https://velox.mit.gov.it/dispositivi/data?draw=1&start=0&length=-1"
FUEL = "https://www.mimit.gov.it/images/exportCSV/anagrafica_impianti_attivi.csv"
OVERPASS = ["https://overpass-api.de/api/interpreter", "https://lz4.overpass-api.de/api/interpreter",
            "https://z.overpass-api.de/api/interpreter", "https://overpass.kumi.systems/api/interpreter"]
ITALY = '[out:json][timeout:180];area["ISO3166-1"="IT"][admin_level=2]->.it;'
OUT = "Data/Routes.geojson"
UA = {"User-Agent": "Portal-catalog-builder/1.0"}
# Census road names that OpenStreetMap writes differently; the two A1 spurs share the ref A1dir and are told apart by latitude.
ROADS = {"A1 VAR": "A1var", "A1 D18NRD": "A1dir N", "A1 D19SUD": "A1dir S"}


def get(url, data=None, accept=None, timeout=240):
    headers = dict(UA, **({"Accept": accept} if accept else {}))
    body = urllib.parse.urlencode(data).encode() if data else None
    req = urllib.request.Request(url, data=body, headers=headers)
    with urllib.request.urlopen(req, timeout=timeout, context=ssl.create_default_context()) as r:
        return r.read()


def overpass(query):
    for attempt in range(3):
        for url in OVERPASS:
            try:
                return json.loads(get(url, {"data": query}))
            except Exception as e:  # mirrors fail often: try the next one
                print(f"  overpass {url.split('/')[2]}: {e}", file=sys.stderr)
        time.sleep(20)
    sys.exit("Overpass non raggiungibile")


def dist(a, b):  # (lat, lon) in metres
    k = math.cos(math.radians((a[0] + b[0]) / 2))
    return math.hypot((a[0] - b[0]) * 111320, (a[1] - b[1]) * 111320 * k)


def heading(a, b):
    return math.degrees(math.atan2((b[1] - a[1]) * math.cos(math.radians(a[0])), b[0] - a[0])) % 360


def turn(h1, h2):
    return abs((h1 - h2 + 180) % 360 - 180)


def length(line):
    return sum(dist(a, b) for a, b in zip(line, line[1:]))


def project(line, p):
    """(lateral metres, distance along line, point on line) of p's closest point."""
    best, along = (1e18, 0, p), 0
    for a, b in zip(line, line[1:]):
        k = math.cos(math.radians(a[0]))
        dx, dy = (b[1] - a[1]) * k, b[0] - a[0]
        L2 = dx * dx + dy * dy
        t = 0 if L2 == 0 else max(0, min(1, ((p[1] - a[1]) * k * dx + (p[0] - a[0]) * dy) / L2))
        q = (a[0] + t * (b[0] - a[0]), a[1] + t * (b[1] - a[1]))
        d = dist(p, q)
        if d < best[0]:
            best = (d, along + dist(a, q), q)
        along += dist(a, b)
    return best


def cut(line, s0, s1):
    """The part of line between distances s0 < s1, with interpolated ends."""
    out, along = [], 0
    for a, b in zip(line, line[1:]):
        L = dist(a, b)
        for s in (s0, s1):
            if along <= s <= along + L and L > 0:
                t = (s - along) / L
                out.append(((a[0] + t * (b[0] - a[0]), a[1] + t * (b[1] - a[1])), s))
        if s0 < along + L and along > s0 and along < s1:
            out.append((a, along))
        along += L
    return [p for p, _ in sorted(out, key=lambda x: x[1])]


def feature(fid, line, **props):
    return {"type": "Feature", "id": fid, "properties": props,
            "geometry": {"type": "LineString", "coordinates": [[round(p[1], 7), round(p[0], 7)] for p in line]}}


def covered(line, official):
    """True when either gate lies within 150 m of a census section driven the same way."""
    for gate, h in ((line[0], heading(line[0], line[1])), (line[-1], heading(line[-2], line[-1]))):
        for t in official:
            if not (min(p[0] for p in t) - 0.01 < gate[0] < max(p[0] for p in t) + 0.01
                    and min(p[1] for p in t) - 0.01 < gate[1] < max(p[1] for p in t) + 0.01):
                continue
            lateral, i = min((project(t[i:i + 2], gate)[0], i) for i in range(len(t) - 1))
            if lateral <= 150 and turn(h, heading(t[i], t[i + 1])) < 60:
                return True
    return False


def census_sections(devices):
    """One record per official section: a road can list the same one under the old system and the new."""
    pattern = re.compile(r"^\s*([^,]+?),.*?TRATTA\s+(.+?)\s*\(?\s*km\s*(\d+)\s*\+\s*(\d+)\)?\s*-\s*(.+?)\s*\(?\s*km\s*(\d+)\s*\+\s*(\d+)\)?.*DIREZIONE\s+(\w+)", re.I)
    place = lambda s: re.sub(r"^All ", "All. ", re.sub(r"\s+DIR\s+\w+.*$", "", s, flags=re.I).strip().title())
    found = {}
    for r in devices:
        model = r.get("modello_dispositivo") or ""
        m = pattern.search(re.sub(r"\s+", " ", r.get("note") or ""))
        # Motorways only: the census gives no usable reference on the state roads, and GPS does not work in the Mont Blanc tunnel.
        if not m or not re.match(r"A\d", m[1]) or not re.search(r"tutor|sicve|vergilius", model, re.I):
            continue
        key = (ROADS.get(m[1], m[1]), int(m[3]) * 1000 + int(m[4]), int(m[6]) * 1000 + int(m[7]))
        if key not in found or ("3.0" in model and "3.0" not in found[key]["system"]):
            found[key] = {"id": r["id"], "road": key[0], "from": key[1], "to": key[2], "start": place(m[2]), "end": place(m[5]), "system": model, "way": m[8].upper()}
    return list(found.values())


class Carriageway:
    """One direction of a road: a line, the distance along it, and the kilometre anchors on it."""

    def __init__(self, line):
        self.line, self.cum, self.grid = line, [0], defaultdict(set)
        for i, (a, b) in enumerate(zip(line, line[1:])):
            self.cum.append(self.cum[-1] + dist(a, b))
            n = int(max(abs(a[0] - b[0]), abs(a[1] - b[1])) / 0.002) + 1
            for k in range(n + 1):
                self.grid[(round((a[0] + (b[0] - a[0]) * k / n) * 200), round((a[1] + (b[1] - a[1]) * k / n) * 200))].add(i)

    def locate(self, p):
        """(metres from the line, metres along it); infinitely far when nothing is within a few hundred metres."""
        cell, best = (round(p[0] * 200), round(p[1] * 200)), (math.inf, 0)
        for i in {i for x in (-1, 0, 1) for y in (-1, 0, 1) for i in self.grid.get((cell[0] + x, cell[1] + y), ())}:
            lateral, along, _ = project(self.line[i:i + 2], p)
            best = min(best, (lateral, self.cum[i] + along))
        return best

    def calibrate(self, points, sign=0):
        """Keeps the anchors that agree with their neighbours. sign is +1 where kilometres grow along the line."""
        found = []
        for p, km, exact in points:
            lateral, s = self.locate(p)
            if lateral < (40 if exact else 350):
                found.append((s, km, exact))
        agree = lambda g: sum(abs((a[0] - g * a[1]) - (b[0] - g * b[1])) < 1500 for a in found for b in found)
        self.sign = sign or max((1, -1), key=agree)
        shifted = sorted((km, s - self.sign * km, exact) for s, km, exact in found)
        self.anchors = []
        for i, (km, off, exact) in enumerate(shifted):
            around = sorted((abs(km - x[0]), x[1]) for j, x in enumerate(shifted) if j != i)[:4]
            middle = sorted(x[1] for x in around)[len(around) // 2] if around else off
            if abs(off - middle) < (400 if exact else 1300):
                self.anchors.append((km, off, exact))

    def position(self, km, extra=()):
        """(metres along the line, metres to the closest exact anchor) for a kilometre point."""
        points = sorted(self.anchors + list(extra))
        exact = [a for a in points if a[2] and abs(a[0] - km) <= 25_000]
        if len(exact) < 3:  # a lone milestone can be mapped wrong
            exact = []
        gap = min((abs(a[0] - km) for a in exact), default=math.inf)
        use = exact or points
        if not use:  # no reference at all: kilometre 0 is where the road begins
            return (km if self.sign > 0 else self.cum[-1] - km), math.inf
        i = bisect.bisect([a[0] for a in use], km)
        lo, hi = use[max(0, i - 1)], use[min(len(use) - 1, i)]
        t = 0 if hi[0] == lo[0] else min(1, max(0, (km - lo[0]) / (hi[0] - lo[0])))
        return self.sign * km + lo[1] + t * (hi[1] - lo[1]), gap


def carriageways(ways, road):
    """Both directions of a road, following its ref and bridging short gaps over other motorways."""
    ref = road.split()[0]
    inside = {"A1dir N": lambda p: p[0] > 41.95, "A1dir S": lambda p: p[0] <= 41.95}.get(road, lambda p: True)
    graph, nodes, entered = ways["graph"], [p for p in ways["refs"][ref] if inside(p)], set()
    if not nodes:
        return []
    for a in nodes:
        entered.update(b for b, _, refs in graph[a] if ref in refs)
    tall = max(p[0] for p in nodes) - min(p[0] for p in nodes) > 0.72 * (max(p[1] for p in nodes) - min(p[1] for p in nodes))
    axis = (lambda p: p[0]) if tall else (lambda p: p[1])
    ends, known, best = sorted(nodes, key=axis), set(nodes), {}
    for source in dict.fromkeys([p for p in nodes if p not in entered] + ends[:3] + ends[-3:]):
        cost, back, heap = {source: 0}, {}, [(0, source)]
        while heap:
            d, n = heapq.heappop(heap)
            if d > cost[n]:
                continue
            for m, step, refs in graph[n]:
                nd = d + step * (1 if ref in refs else 6)
                if nd < cost.get(m, math.inf):
                    cost[m], back[m] = nd, n
                    heapq.heappush(heap, (nd, m))
        for way in (1, -1):
            # The longest stretch of road without detours.
            score, end = max((5 * dist(p, source) - cost[p] if way * (axis(p) - axis(source)) > 0 else 0, p) for p in cost if p in known)
            if score > best.get(way, (0,))[0]:
                line = [end]
                while line[-1] in back:
                    line.append(back[line[-1]])
                best[way] = (score, line[::-1])
    return [Carriageway(line) for _, line in best.values()]


def road_network():
    ways = {"graph": defaultdict(list), "refs": defaultdict(set)}
    for w in overpass(ITALY + 'way["highway"="motorway"](area.it);out tags geom;')["elements"]:
        line, refs = [(p["lat"], p["lon"]) for p in w["geometry"]], set(re.sub(r"\s", "", w["tags"].get("ref", "")).split(";"))
        one = w["tags"].get("oneway", "yes")
        for a, b in zip(line, line[1:]):
            if one != "-1":
                ways["graph"][a].append((b, dist(a, b), refs))
            if one in ("-1", "no"):
                ways["graph"][b].append((a, dist(a, b), refs))
        for ref in refs:
            ways["refs"][ref].update(line)
    return ways


def kilometre_points(nodes):
    """(position, metres, road or "", exact) from the OpenStreetMap milestones and the motorway fuel stations."""
    points = []
    for n in nodes:
        m = re.match(r"\s*(\d+)(?:[.,+](\d+))?", n["tags"].get("distance", ""))
        if n["tags"].get("highway") == "milestone" and m:
            points.append(((n["lat"], n["lon"]), 1000 * float(f"{m[1]}.{m[2] or 0}"), re.sub(r"\s", "", n["tags"].get("ref", "")), True))
    for row in csv.reader(io.StringIO(get(FUEL).decode("utf-8", "replace")), delimiter="|"):
        if len(row) == 10 and row[3] == "Autostradale":
            road, m = re.search(r"\bA\s*/?\s*(\d+)\b", row[5]), re.search(r"km\W*(\d+)(?:\s*[+.,]\s*(\d{1,3}))?", row[5], re.I)
            if road and m and row[8] and row[9]:
                spur = "dir" if re.search(r"dir\w*\.? roma (nord|sud)", row[5], re.I) else ""
                points.append(((float(row[8]), float(row[9])), 1000 * float(f"{m[1]}.{m[2] or 0}"), f"A{road[1]}{spur}", False))
    return list(dict.fromkeys(points))


def official_sections(devices):
    ways = road_network()
    nodes = overpass(ITALY + '(node["highway"~"^(milestone|speed_camera)$"](area.it);node["man_made"="gantry"](area.it);'
                     'way["man_made"="gantry"](area.it););out center tags;')["elements"]
    points = kilometre_points(nodes)
    gantries = [(p["lat"], p["lon"]) for n in nodes if n["tags"].get("highway") != "milestone" for p in [n.get("center", n)]]
    by_road, out = defaultdict(list), []
    for s in census_sections(devices):
        by_road[s["road"]].append(s)
    for road, sections in sorted(by_road.items()):
        lines = carriageways(ways, road)
        mine = [(p, km, exact) for p, km, ref, exact in points if ref == road.split()[0] or exact and (not ref or ref[0] == "E")]
        for line in lines:
            line.calibrate(mine)
        lines.sort(key=lambda c: -len(c.anchors))
        for line in lines:
            if not line.anchors:  # the census says which way the kilometres grow
                axis, way = {"NORD": (0, 1), "SUD": (0, -1), "EST": (1, 1), "OVEST": (1, -1)}[sections[0]["way"]]
                follows = way * (line.line[-1][axis] - line.line[0][axis]) > 0
                line.sign = 1 if follows == (sections[0]["to"] > sections[0]["from"]) else -1
            elif line is not lines[0]:
                line.calibrate(mine, -lines[0].sign)
        for line in lines:
            driven = [s for s in sections if line.sign * (s["to"] - s["from"]) > 0]
            out += place_sections(road, line, driven, gantries)
    return out


def place_sections(road, line, sections, gantries):
    gates = sorted({s[k] for s in sections for k in ("from", "to")})
    marks = sorted(along for p in gantries for lateral, along in [line.locate(p)] if lateral < 15)
    nearest = lambda s: min((m - s for m in marks), key=abs, default=math.inf)

    def snap(at, limit):
        """Moves each gate to its gantry; a gantry between two gates goes to the closer one."""
        moved = {}
        for km, s in at.items():
            off = nearest(s)
            if abs(off) <= limit and min(at.values(), key=lambda other: abs(other - s - off)) == s:
                moved[km] = s + off
        return moved

    # Gates near a milestone first: the gantries they land on then serve as references for the others.
    close = {km: line.position(km) for km in gates}
    placed = {km: s for km, (s, gap) in close.items() if gap <= 6000}
    sure = snap(placed, 600)
    sure.update({km: placed[km] for km in placed if km not in sure and close[km][1] <= 1500})
    known = [(km, s - line.sign * km, True) for km, s in sure.items()]
    rest = {km: line.position(km, known)[0] for km in gates if km not in sure}
    shifted = {}
    for km, s in rest.items():
        # Few references: the gates around must line up with the gantries all together.
        around = [p for q, p in rest.items() if abs(q - km) <= 40_000]
        fit = lambda o: sum(max(0, 150 - abs(nearest(p + o))) for p in around)
        shift = max(range(-3000, 3001, 25), key=lambda o: (fit(o), -abs(o)))
        hits = sum(abs(nearest(p + shift)) <= 100 for p in around)
        shifted[km] = s + (shift if hits >= 4 and hits >= 0.6 * len(around) else 0)
    sure.update(snap(shifted, 300))
    placed = {**placed, **shifted, **sure}
    out = []
    for section in sections:
        a, b = placed[section["from"]], placed[section["to"]]
        end = line.cum[-1]
        # The first gate of a road can stand just outside the stretch mapped as motorway.
        a, b = (0 if -1000 < a < 0 else a), (end if end < b < end + 1000 else b)
        declared = abs(section["to"] - section["from"])
        if not 0 <= a < b <= end or abs(b - a - declared) > max(500, 0.1 * declared):
            print(f"  scartata {road} {section['start']} → {section['end']}: {round(b - a)} m invece di {declared}")
            continue
        good = section["from"] in sure and section["to"] in sure and abs(b - a - declared) <= max(200, 0.03 * declared)
        out.append(feature(f"mit{section['id']}", cut(line.line, a, b), highway=re.match(r"A\d+", road)[0], start=section["start"],
                           end=section["end"], system=section["system"], verified="yes" if good else "no"))
    return out


def osm_sections(official):
    q = (ITALY + 'relation["enforcement"="average_speed"](area.it)->.r;.r out geom;way(r.r:"section");out tags;')
    els = overpass(q)["elements"]
    refs = {e["id"]: e.get("tags", {}).get("ref", "") for e in els if e["type"] == "way"}
    kept, why = [], Counter()
    for r in (e for e in els if e["type"] == "relation"):
        ms = r["members"]
        pts = lambda role: [(m["lat"], m["lon"]) for m in ms if m["role"] == role and m["type"] == "node"]
        start = (pts("from") or pts("device")[:1] or [None])[0]
        end = (pts("to") or pts("device")[1:2] or [None])[0]
        if not start or not end or dist(start, end) < 500:
            why["senza portali o sotto 500 m"] += 1
            continue
        ways = [[(g["lat"], g["lon"]) for g in m["geometry"]] for m in ms
                if m["type"] == "way" and m["role"] == "section" and m.get("geometry")]
        found = (chain(ways, start, end), None) if ways else (road_between(start, end) or (None, None))
        line, path_road = found
        if not line:
            why["geometria non concatenabile"] += 1
            continue
        if covered(line, official):
            why["già nel censimento"] += 1
            continue
        road = Counter(refs.get(m["ref"], "") for m in ms if m["type"] == "way" and m["role"] == "section").most_common(1)
        road = (road[0][0] if road else path_road or "").split(";")[0].replace(" ", "")
        tags = r.get("tags", {})
        label = (tags.get("name") if len(tags.get("name", "")) <= 30 else None) or (f"limite {tags['maxspeed']}" if tags.get("maxspeed") else "velocità media")
        kept.append(feature(f"osm{r['id']}", line, highway=road, name=f"{road or 'Tratta'} · {label}",
                            system="velocità media", verified="no"))
    print(f"OSM: {len(kept)} tratte nuove; escluse {dict(why)}")
    return kept


def road_between(start, end):
    """Shortest drivable path between two gates over the OSM roads around them; None if there is none."""
    import heapq
    pad = 0.01
    box = (min(start[0], end[0]) - pad, max(start[0], end[0]) + pad, min(start[1], end[1]) - pad, max(start[1], end[1]) + pad)
    kinds = "motorway|trunk|primary|secondary|tertiary|unclassified|residential|motorway_link|trunk_link|primary_link|secondary_link|tertiary_link"
    found = overpass(f'[out:json][timeout:90];way["highway"~"^({kinds})$"]({box[0]},{box[2]},{box[1]},{box[3]});out tags geom;')
    rows = [([(g["lat"], g["lon"]) for g in w["geometry"]], w.get("tags", {}).get("oneway", ""), w.get("tags", {}).get("ref", ""))
            for w in found["elements"] if w["type"] == "way" and w.get("geometry")]
    graph, refs = {}, {}
    for w, one, ref in rows:
        for p in w:
            refs.setdefault(p, ref)
        if one == "-1":
            w = w[::-1]
        for a, b in zip(w, w[1:]):
            graph.setdefault(a, []).append(b)
            if one not in ("yes", "-1", "true", "1"):
                graph.setdefault(b, []).append(a)
    if not graph:
        return None
    nodes = list(graph)
    s0, s1 = min(nodes, key=lambda n: dist(n, start)), min(nodes, key=lambda n: dist(n, end))
    if dist(s0, start) > 40 or dist(s1, end) > 40:
        return None
    best, back, heap = {s0: 0}, {}, [(0, s0)]
    while heap:
        d, n = heapq.heappop(heap)
        if n == s1:
            break
        if d > best.get(n, 1e18):
            continue
        for m in graph.get(n, []):
            nd = d + dist(n, m)
            if nd < best.get(m, 1e18):
                best[m], back[m] = nd, n
                heapq.heappush(heap, (nd, m))
    if s1 not in best:
        return None
    line = [s1]
    while line[-1] != s0:
        line.append(back[line[-1]])
    road = Counter(refs.get(p, "") for p in line if refs.get(p)).most_common(1)
    line = [start] + line[::-1] + [end]
    return (line, road[0][0] if road else "") if length(line) <= 1.6 * dist(start, end) + 300 else None


def chain(ways, start, end):
    """Orders the section ways from start to end; None when they do not join up."""
    if not ways:
        return None
    pool, line, used = list(ways), [start], set()
    i, k = min(((i, k) for i, w in enumerate(pool) for k in range(len(w))), key=lambda ik: dist(pool[ik[0]][ik[1]], start))
    if dist(pool[i][k], start) > 80:
        return None
    w = pool[i]
    part = w[k:] if dist(w[-1], end) <= dist(w[0], end) else w[:k + 1][::-1]
    line += part; used.add(i)
    while dist(line[-1], end) > 80:
        cands = [(dist(line[-1], w[0]), j, w) for j, w in enumerate(pool) if j not in used] + \
                [(dist(line[-1], w[-1]), j, w[::-1]) for j, w in enumerate(pool) if j not in used]
        if not cands:
            break
        d, j, w = min(cands)
        if d > 80:
            break
        line += w[1:]; used.add(j)
    j = min(range(len(line)), key=lambda j: dist(line[j], end))
    line = line[:j + 1] + [end]
    if dist(line[-2], end) > 80 or length(line) > 1.6 * dist(start, end) + 300:
        return None
    return line

if __name__ == "__main__":
    official = official_sections(json.loads(get(MIT))["data"])
    features = official + osm_sections([[(c[1], c[0]) for c in f["geometry"]["coordinates"]] for f in official])
    with open(OUT, "w") as f:
        json.dump({"type": "FeatureCollection", "license": "https://opendatacommons.org/licenses/odbl/1-0/",
                   "attribution": "© OpenStreetMap contributors, ODbL 1.0. Kilometre points: Ministero delle Infrastrutture e dei "
                                  "Trasporti (velox.mit.gov.it) and Ministero delle Imprese e del Made in Italy (IODL 2.0).",
                   "features": features}, f, ensure_ascii=False, separators=(",", ":"))
    print(f"scritto {OUT}: {len(features)} tratte, {sum(f['properties']['verified'] == 'yes' for f in features)} verificate")
