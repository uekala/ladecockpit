"""0.62.0: Akku niedrig, einmal je Entladung."""
import asyncio
import dataclasses
from datetime import UTC, datetime

from app import lowbattery

NOW = datetime(2026, 12, 17, 18, 0, tzinfo=UTC)
PLAN = {"text": "Tipp: heute Nacht in Willich laden."}
SITES = [{"name": "Willich", "km": 4.2, "free": 6, "total": 12, "closed": False},
         {"name": "Krefeld", "km": 9.0, "free": 0, "total": 8, "closed": False}]


class FakeHA:
    configured = True

    def __init__(self):
        self.events = []

    async def fire_event(self, event, data):
        self.events.append(data)
        return True

    async def call_service(self, *a, **k):
        return True


def run(settings, db, socs, *, charging=(), source="live", sites=None, **over):
    """Spielt die Akkustände nacheinander durch und gibt die Meldungen zurück."""
    ha = FakeHA()
    state = {}

    async def build():
        return {"status": {"soc": state["soc"], "soc_source": source, "floor": 20, "range": 140,
                           "charging": state["soc"] in charging},
                "nearby": {"sites": sites} if sites is not None else None,
                "forecast": {"plan": PLAN}, "distance_unit": "km"}

    s = dataclasses.replace(settings, **{"lang": "de", "low_notify": True, "low_margin": 5, **over})
    n = lowbattery.LowBatteryNotifier(s, db, ha, build)
    out = []
    for soc in socs:
        state["soc"] = soc
        msg = asyncio.run(n.check(NOW))
        if msg:
            out.append(msg)
    return out, ha


def test_once_per_discharge(settings, db):
    msgs, ha = run(settings, db, [40, 30, 26, 24, 25, 24, 22, 18])
    assert len(msgs) == 1 and len(ha.events) == 1
    m = msgs[0]
    assert m["kind"] == "low" and m["soc"] == 24 and m["floor"] == 20
    assert "Akku 24 %" in m["text"] and "140 km" in m["text"] and "Willich" in m["text"]   # Ladetermin


def test_rearms_after_charging(settings, db):
    msgs, _ = run(settings, db, [24, 28, 31, 24], charging=(28,))
    assert [m["soc"] for m in msgs] == [24, 24]
    db.kv_set(lowbattery.KV_KEY, "1")
    msgs2, _ = run(settings, db, [24, 28, 24])                        # nur 3 Punkte drüber: still
    assert [m["soc"] for m in msgs2] == [24]


def test_nearby_free_sites_first(settings, db):
    msgs, _ = run(settings, db, [23], sites=SITES)
    text = msgs[0]["text"]
    assert "Frei in der Nähe: Willich 6 von 12 (4 km)" in text and "Krefeld" not in text and "Tipp" not in text


def test_quiet_cases(settings, db):
    assert run(settings, db, [22], source="last")[0] == []           # letzter bekannter Wert: nichts
    assert run(settings, db, [22], charging=(22,))[0] == []          # lädt gerade
    assert run(settings, db, [22], low_notify=False)[0] == []
    assert run(settings, db, [21], low_margin=0)[0] == []            # Schwelle genau an der Untergrenze
    assert run(settings, db, [19], low_margin=0)[0][0]["soc"] == 19


def test_english(settings, db):
    msg = lowbattery.notice({"soc": 23.4, "floor": 20, "range": None}, [], None, "km", "en")
    assert msg["title"] == "Ladecockpit: battery low" and msg["text"] == "Battery 23 %, your minimum is 20 %."
