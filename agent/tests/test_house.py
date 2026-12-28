import asyncio

import httpx
import pytest

from deskpanel_agent.collectors.house import CACHE_KEY, KEY_MSG, HouseCollector
from deskpanel_agent.config import HomeflixNodeCfg, HouseCfg
from deskpanel_agent.storage import Store

KEY = "k" * 40
DATA = {"online": True, "latest": {"t": 1000, "pct": 82.4, "v": 12.1, "mains": "on", "bulb": {"pct": 64, "mv": 3920}},
        "trend": {"state": "Charging"},
        "eta": {"pack": {"mode": "full", "h": 1.67}, "bulb": {"mode": "left", "h": 4}}}
POWER = {"current": None, "month": {"count": 3}}
PANEL = {"jellyfin": True, "downloader": True, "tailscale": True, "temp_c": 38.2,
         "battery": {"pct": 85, "status": "charging", "plugged": True},
         "net": {"down_bps": 5000, "up_bps": 10, "of": "downloads"},
         "storage": {"total": 100, "free": 60, "films": 15, "bytes": 30}, "uptime_s": 60,
         "downloads": [{"name": "Film", "state": "downloading", "pct": 43, "size": 10, "left": 5, "down_bps": 3, "eta_s": 9}]}


class FakeHub:
    def __init__(self):
        self.sent = []

    def publish(self, topic, data):
        self.sent.append(data if isinstance(data, dict) else data.model_dump(mode="json"))


@pytest.fixture
def world(tmp_path):
    """The battery page and one Homeflix phone; `state` says how they answer."""
    state = {"data": DATA, "power": POWER, "panel": PANEL, "panel_code": 200, "down": set(), "calls": []}

    def answer(req: httpx.Request) -> httpx.Response:
        host = req.url.host
        state["calls"].append((host, req.headers.get("authorization")))
        if host in state["down"]:
            raise httpx.ConnectError("no route")
        if host == "fold":
            return httpx.Response(state["panel_code"], json=state["panel"])
        return httpx.Response(200, json=state["power" if req.url.path.endswith("power") else "data"])

    store = Store(tmp_path / "t.db")
    cfg = HouseCfg(battery_url="https://pack/", homeflix=[HomeflixNodeCfg(name="Homeflix", url="http://fold:8888", key=KEY)])

    def make():
        c = HouseCollector(store, cfg, httpx.AsyncClient(transport=httpx.MockTransport(answer)))
        c.hub = FakeHub()
        return c

    return state, make, store


async def both(c):
    await c.poll_power()
    await c.poll_nodes()
    return c.hub.sent[-1]


async def test_everything_running(world):
    state, make, _ = world
    c = make()
    await c.poll_power()
    assert c.hub.sent == []  # not before the phones were asked too
    await c.poll_nodes()
    d = c.hub.sent[-1]
    assert d["power_online"] and d["mains"] is True and d["cut_since"] is None and d["cuts_month"] == 3
    assert d["pack"] == {"pct": 82.4, "volts": 12.1, "state": "charging", "eta_min": 100}
    assert d["bulb"] == {"pct": 64, "volts": 3.92, "state": "battery", "eta_min": 240}
    n = d["nodes"][0]
    assert n["online"] and n["battery_pct"] == 85 and n["charging"] is True and n["net_of"] == "downloads"
    assert n["downloads"][0]["name"] == "Film"


async def test_the_key_goes_only_to_its_phone(world):
    state, make, _ = world
    await both(make())
    assert {a for h, a in state["calls"] if h == "pack"} == {None}
    assert {a for h, a in state["calls"] if h == "fold"} == {f"Bearer {KEY}"}


async def test_power_cut(world):
    state, make, _ = world
    state["data"] = {**DATA, "latest": {**DATA["latest"], "mains": "off"}, "trend": {"state": "Measuring"},
                     "eta": {"pack": None, "bulb": None}}
    state["power"] = {"current": {"start": 777}, "month": {"count": 4}}
    d = await both(make())
    assert d["mains"] is False and d["cut_since"] == 777
    assert d["pack"]["state"] == "battery" and d["pack"]["eta_min"] is None
    assert d["bulb"]["state"] == "steady"


async def test_full_battery(world):
    state, make, _ = world
    state["data"] = {**DATA, "latest": {**DATA["latest"], "pct": 100}, "trend": {"state": "Resting"}, "eta": {}}
    assert (await both(make()))["pack"]["state"] == "full"


async def test_one_miss_is_not_offline_and_last_values_stay(world):
    state, make, store = world
    c = make()
    await both(c)
    state["down"] = {"fold", "pack"}
    d = await both(c)
    assert d["nodes"][0]["online"] and d["power_online"]
    d = await both(c)
    assert not d["nodes"][0]["online"] and not d["power_online"]
    assert d["nodes"][0]["battery_pct"] == 85 and d["pack"]["pct"] == 82.4 and d["nodes"][0]["last_seen"]
    # The laptop restarts while home is still away: the last values are remembered.
    c = make()
    await c.setup()
    d = await both(c)
    assert not d["nodes"][0]["online"] and d["nodes"][0]["battery_pct"] == 85 and d["pack"]["pct"] == 82.4
    assert KEY not in str(store.get(CACHE_KEY))


async def test_monitor_offline_keeps_the_reading(world):
    state, make, _ = world
    state["data"] = {**DATA, "online": False, "trend": {"state": "Offline"}, "eta": {"pack": None, "bulb": None}}
    d = await both(make())
    assert not d["power_online"] and d["pack"]["pct"] == 82.4 and d["power_at"] == 1000


async def test_wrong_key_says_so(world):
    state, make, _ = world
    state["panel_code"] = 401
    n = (await both(make()))["nodes"][0]
    assert not n["online"] and n["problem"] == KEY_MSG


async def test_no_data_ever(world):
    state, make, _ = world
    state["data"] = {"online": False, "latest": None}
    d = await both(make())
    assert d["pack"] is None and not d["power_online"]


async def test_unconfigured(tmp_path):
    c = HouseCollector(Store(tmp_path / "t.db"), HouseCfg())
    c.hub = FakeHub()
    await c.setup()
    assert c.hub.sent[0]["status"] == "unconfigured" and c.loops() == []


async def test_asks_only_while_the_page_is_open(world):
    state, make, _ = world
    c = make()
    await c.start(c.hub)
    await asyncio.sleep(.05)
    assert state["calls"] == []
    c.on_demand("house", True)
    await asyncio.sleep(.1)
    assert len(state["calls"]) == 3 and c.hub.sent
    c.on_demand("house", False)
    c.on_demand("house", True)  # opened again at once: not asked again before it's due
    await asyncio.sleep(.05)
    assert len(state["calls"]) == 3
    await c.stop()
