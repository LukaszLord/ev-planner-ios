#!/usr/bin/env python3
"""EV Planner: serwer próbny do zdjęć ekranu auta w symulatorze (ci/symulator-carplay.sh). Dane są przykładowe, nie z rejestrów.
/rob?co=… kolejkuje polecenie dla aplikacji, /pokaz?stos=… oddaje je aplikacji (CarDemo.swift) i zapisuje, co jest na ekranie. /konto?filter={…} zmienia filtry mapy na przykładowym koncie."""
import datetime, json, math, os, sys
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qs, urlparse

WZOR = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'testy-carplay', 'planer.json'), encoding='utf-8'))
POLECENIA = []
OSTATNI = [None]


def stacja(id, nazwa, miasto, lat, lon, kw, cena, wolne, wszystkie, **wiecej):
    """Ładowarka w takim zapisie, jaki oddaje /api/stations."""
    s = dict(id=id, name=nazwa, city=miasto, country='PL', lat=lat, lon=lon, maxPowerKw=kw, favorite=id in (101, 104),
             watch=dict(free=wolne, known=wszystkie, all=wszystkie, down=0), hours=dict(always=True, open=True),
             plugs=[dict(type='Ccs2', current='dc', free=wolne, known=wszystkie)])
    if cena:
        s.update(chargerPricePerKwhGross=cena, chargerPricePerKwh=round(cena / 1.23, 4),
                 session80=dict(cost=round(cena * 65 / 1.23, 2), costGross=round(cena * 65, 2), minutes=31))
    return dict(s, **wiecej)


STACJE = [
    stacja(101, 'Orlen Charge Marki', 'Marki', 52.325, 21.105, 150, 2.69, 3, 4),
    stacja(102, 'GreenWay Targówek', 'Warszawa', 52.285, 21.058, 100, 2.95, 0, 2),
    stacja(103, 'Ionity Janki', 'Janki', 52.128, 20.888, 350, 3.10, 5, 6),
    stacja(104, 'Tesla Supercharger Jabłonna', 'Jabłonna', 52.38, 20.92, 250, 2.15, 7, 12),
    stacja(105, 'Powerdot Wola', 'Warszawa', 52.232, 20.955, 120, 2.49, 1, 2),
    stacja(106, 'EkoEnergetyka Ursynów', 'Warszawa', 52.15, 21.045, 180, None, 2, 2, freeOldHours=94),
    # blisko auta: pojedyncze pinezki widać tylko wtedy, gdy nie leżą na sobie (grupę Apple rysuje po swojemu)
    stacja(107, 'GreenWay Powiśle', 'Warszawa', 52.2425, 21.030, 100, 2.79, 1, 2),
    stacja(108, 'Orlen Charge Mokotów', 'Warszawa', 52.2125, 21.019, 150, 2.69, 0, 2),
]
# postoje z przykładowej trasy mają własne numery, więc dopisujemy je do listy
for w in WZOR['plan']['variants']:
    for p in w['stops']:
        if p['stationId'] not in [s['id'] for s in STACJE]:
            STACJE.append(stacja(p['stationId'], p['name'], p['city'], p['lat'], p['lon'], p['powerKw'], p['pricePerKwhGross'], 1, 2))


def km(a, b, c, d):
    return math.hypot((d - b) * math.cos(math.radians(a)), c - a) * 111.195


def plan():
    """Przykładowa trasa przesunięta w czasie tak, jakby liczyła się teraz."""
    ile = datetime.datetime.now(datetime.timezone.utc) - datetime.datetime.fromisoformat(WZOR['plan']['departure'][:19] + '+00:00')
    p = json.loads(json.dumps(WZOR['plan']))
    for w in p['variants']:
        for x in [w] + w['stops']:
            x['arriveAt'] = (datetime.datetime.fromisoformat(x['arriveAt'][:19] + '+00:00') + ile).isoformat()
    return p


class Serwer(BaseHTTPRequestHandler):
    def log_message(self, *a): pass

    def oddaj(self, o):
        d = json.dumps(o).encode()
        self.send_response(200)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(d)))
        self.end_headers()
        self.wfile.write(d)

    def do_GET(self):
        u = urlparse(self.path)
        q = {k: v[0] for k, v in parse_qs(u.query).items()}
        if u.path == '/rob':
            POLECENIA.append(q['co'])
            return self.oddaj({})
        if u.path == '/konto':  # „kierowca zmienił filtry mapy w aplikacji”: ekran auta ma to sam zauważyć
            WZOR['me']['settings']['filter'] = json.loads(q['filter'])
            return self.oddaj({})
        if u.path == '/pokaz':
            if q.get('stos') != OSTATNI[0] or POLECENIA:
                OSTATNI[0] = q.get('stos')
                print('pokaz', OSTATNI[0], POLECENIA[:1], flush=True)
            return self.oddaj({'co': POLECENIA.pop(0)} if POLECENIA else {})
        print(self.command, self.path, flush=True)
        if u.path == '/api/stations' and 'ids' in q:
            return self.oddaj([dict(s, distanceKm=km(52.2297, 21.0122, s['lat'], s['lon'])) for s in STACJE if str(s['id']) in q['ids'].split(',')])
        if u.path in ('/api/stations', '/api/me/favorites'):
            lat, lon = float(q.get('lat', 52.2297)), float(q.get('lon', 21.0122))
            l = [dict(s, distanceKm=km(lat, lon, s['lat'], s['lon'])) for s in STACJE]
            l = [s for s in l if (s['favorite'] if 'favorites' in u.path else s['distanceKm'] <= float(q['radiusKm']))]
            nazwy = set()  # postój przykładowej trasy to ta sama ładowarka co na liście: dwie pinezki w jednym punkcie zawsze by się zlały
            l = [s for s in l if not (s['name'] in nazwy or nazwy.add(s['name']))]
            if 'favorites' not in u.path:  # filtry jak na prawdziwym serwerze, tyle ile trzeba do zdjęć
                l = [s for s in l if s['maxPowerKw'] >= float(q.get('minKw', 0)) and q.get('operator', '').lower() in s['name'].lower()
                     and (s['watch']['free'] > 0 or 'availableOnly' not in q)
                     and ('maxPrice' not in q or s.get('chargerPricePerKwhGross', 99) <= float(q['maxPrice']))]
            return self.oddaj(sorted(l, key=lambda s: s['distanceKm']))
        self.oddaj({'/api/me': WZOR['me'], '/api/me/car-link': {'link': None, 'available': True}}.get(u.path, []))

    def do_PUT(self):
        """Zapis ustawień z ekranu auta: przykładowe konto je zapamiętuje."""
        o = json.loads(self.rfile.read(int(self.headers.get('Content-Length', 0))))
        print(self.command, self.path, flush=True)
        if self.path == '/api/me/settings':
            WZOR['me']['settings'].update(o)
        else:
            for a in WZOR['me']['settings']['vehicles']:
                a.update(o)
        self.oddaj({})

    def do_POST(self):
        self.rfile.read(int(self.headers.get('Content-Length', 0)))
        print(self.command, self.path, flush=True)
        self.oddaj(plan())


HTTPServer(('127.0.0.1', int(sys.argv[1]) if len(sys.argv) > 1 else 8123), Serwer).serve_forever()
