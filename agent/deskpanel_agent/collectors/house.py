"""`house` topic: the batteries at home (the router's pack and the LED bulb) and the phones
running Homeflix.

The batteries come from the battery page's public read-only API (`GET /api/data`,
`GET /api/power`). Each Homeflix phone answers `GET /api/panel` with its health and unfinished
downloads; that needs the phone's own panel key, which opens nothing else and is never logged.

Everything is polled only while the House page is open somewhere: phones every 15 s, batteries
every 60 s. A phone that stops answering, or a battery monitor that stops reporting, keeps its
last known values, also across restarts of the agent.
"""
from __future__ import annotations

import asyncio
import logging
from typing import Any

import httpx

from ..config import HomeflixNodeCfg, HouseCfg
from ..hub import now_ms
from ..protocol import HouseBattery, HouseData, HouseDownload, HouseNode
from ..storage import Store
from .base import BaseProvider

log = logging.getLogger(__name__)

NODES_S = 15
POWER_S = 60
MISSES = 2          # one lost answer (a relay hiccup) isn't "offline" yet
CACHE_KEY = "house.cache"
UNCONFIGURED_MSG = ("Add your battery page and Homeflix phones under [house] in "
                    "~/.deskpanel/config.toml on the laptop.")
KEY_MSG = "The panel key doesn't match"
OLD_MSG = "Homeflix here has no panel key yet"


def _num(v: Any) -> float | None:
    return float(v) if isinstance(v, (int, float)) and not isinstance(v, bool) else None


def _int(v: Any) -> int | None:
    n = _num(v)
    return None if n is None else int(n)


def _dict(v: Any) -> dict:
    return v if isinstance(v, dict) else {}


def _battery(pct: Any, volts: float | None, eta: Any, state: str | None) -> HouseBattery:
    eta = _dict(eta)
    mode = {"full": "charging", "left": "battery"}.get(eta.get("mode"))
    p, h = _num(pct), _num(eta.get("h"))
    state = mode or state
    if p is not None and p >= 99 and state != "battery":
        state = "full"
    fits = mode is not None and mode == state
    return HouseBattery(pct=p, volts=volts, state=state, eta_min=round(h * 60) if fits and h is not None else None)


def apply_power(d: HouseData, data: dict, power: dict | None) -> None:
    """The battery page's answers into `d`. Offline: the last reading stays, without a forecast."""
    latest = data.get("latest")
    if not isinstance(latest, dict):
        d.power_online = False
        return
    d.power_online = bool(data.get("online"))
    d.power_at = _int(latest.get("t"))
    mains = latest.get("mains")
    if mains in ("on", "off"):
        d.mains = mains == "on"
    eta, trend = _dict(data.get("eta")), _dict(data.get("trend")).get("state")
    pack_state = "battery" if mains == "off" or trend == "Discharging" else "charging" if trend == "Charging" else "steady"
    d.pack = _battery(latest.get("pct"), _num(latest.get("v")), eta.get("pack"), pack_state)
    bulb = latest.get("bulb")
    if isinstance(bulb, dict):
        mv = _num(bulb.get("mv"))
        d.bulb = _battery(bulb.get("pct"), None if mv is None else mv / 1000, eta.get("bulb"), "steady")
    elif d.power_online:
        d.bulb = None  # the monitor reports, but it can't hear the bulb
    if power is not None:
        d.cut_since = _int(_dict(power.get("current")).get("start"))
        d.cuts_month = _int(_dict(power.get("month")).get("count"))


def build_node(cfg: HomeflixNodeCfg, j: dict, at: int) -> HouseNode:
    """GET /api/panel -> the node."""
    bat, net, sto = _dict(j.get("battery")), _dict(j.get("net")), _dict(j.get("storage"))
    states = ("downloading", "waiting", "paused", "checking")
    plugged = bat.get("plugged")
    return HouseNode(
        name=cfg.name, model=cfg.model, online=True, last_seen=at,
        jellyfin=j.get("jellyfin"), downloader=j.get("downloader"), tailscale=j.get("tailscale"),
        temp_c=_num(j.get("temp_c")), battery_pct=_num(bat.get("pct")),
        charging=plugged if isinstance(plugged, bool) else None,
        down_bps=_num(net.get("down_bps")), up_bps=_num(net.get("up_bps")),
        net_of="downloads" if net.get("of") == "downloads" else "phone",
        storage_total=_int(sto.get("total")), storage_free=_int(sto.get("free")),
        films=_int(sto.get("films")), media_bytes=_int(sto.get("bytes")), uptime_s=_int(j.get("uptime_s")),
        downloads=[HouseDownload(name=str(t.get("name") or "Getting details")[:120],
                                 state=t["state"] if t.get("state") in states else "waiting",
                                 pct=_num(t.get("pct")) or 0, size=_int(t.get("size")) or 0,
                                 left=_int(t.get("left")) or 0, down_bps=_num(t.get("down_bps")) or 0,
                                 eta_s=_int(t.get("eta_s")))
                   for t in (j.get("downloads") or []) if isinstance(t, dict)],
    )


class HouseCollector(BaseProvider):
    topics = ("house",)

    def __init__(self, store: Store, cfg: HouseCfg, client: httpx.AsyncClient | None = None):
        super().__init__()
        self.store, self.cfg, self.client = store, cfg, client
        self.data = HouseData(power_set=bool(cfg.battery_url),
                              nodes=[HouseNode(name=n.name, model=n.model) for n in cfg.homeflix])
        self.misses = [0] * len(cfg.homeflix)
        self.power_misses = 0
        self._waiters: set[asyncio.Event] = set()
        # Nothing is shown until both have had a first go, or phones would flash up as offline.
        self._first = {k for k, on in (("power", cfg.battery_url), ("nodes", cfg.homeflix)) if on}

    @property
    def configured(self) -> bool:
        return bool(self.cfg.battery_url or self.cfg.homeflix)

    async def setup(self) -> None:
        if not self.configured:
            self.publish("house", {"status": "unconfigured", "message": UNCONFIGURED_MSG})
            return
        raw = self.store.get(CACHE_KEY)
        if not raw:
            return
        try:
            old = HouseData.model_validate(raw)
        except Exception:  # noqa: BLE001
            return
        known = {n.name: n for n in old.nodes}
        nodes = [known.get(n.name, n).model_copy(update={"online": False, "problem": None, "model": n.model})
                 for n in self.data.nodes]
        self.data = old.model_copy(update={"nodes": nodes, "power_online": False, "power_set": self.data.power_set})
        # Not published: nothing is known to be offline yet. The first round says how things are.

    def loops(self) -> list[str]:
        if not self.configured:
            return []
        return (["power_loop"] if self.cfg.battery_url else []) + (["nodes_loop"] if self.cfg.homeflix else [])

    def _show(self, what: str) -> None:
        self._first.discard(what)
        if self._first:
            return
        self.publish("house", self.data)
        self.store.set(CACHE_KEY, self.data.model_dump(mode="json"))

    async def _client(self) -> httpx.AsyncClient:
        if self.client is None:
            self.client = httpx.AsyncClient(timeout=httpx.Timeout(12, connect=6), headers={"User-Agent": "DeskPanel"})
        return self.client

    # ------------------------------------------------------------ batteries

    async def poll_power(self) -> None:
        c, base = await self._client(), (self.cfg.battery_url or "").rstrip("/")

        async def get(path: str, **params: str) -> dict:
            r = await c.get(base + path, params=params)
            r.raise_for_status()
            j = r.json()
            if not isinstance(j, dict):
                raise ValueError("unexpected answer")
            return j

        data, power = await asyncio.gather(get("/api/data", range="6h"), get("/api/power"), return_exceptions=True)
        if isinstance(data, asyncio.CancelledError) or isinstance(power, asyncio.CancelledError):
            raise asyncio.CancelledError
        if isinstance(data, BaseException):
            self.power_misses += 1
            if self.power_misses == MISSES:
                log.info("house: battery page unreachable (%s)", type(data).__name__)
            if self.power_misses >= MISSES:
                self.data.power_online = False
        else:
            self.power_misses = 0
            apply_power(self.data, data, power if isinstance(power, dict) else None)
        self._show("power")

    # ------------------------------------------------------------ Homeflix

    async def _poll_node(self, i: int) -> None:
        cfg, c = self.cfg.homeflix[i], await self._client()
        problem = None
        try:
            r = await c.get(cfg.url.rstrip("/") + "/api/panel", headers={"Authorization": f"Bearer {cfg.key}"})
            if r.status_code == 200:
                j = r.json()
                if not isinstance(j, dict):
                    raise ValueError("unexpected answer")
                self.misses[i] = 0
                self.data.nodes[i] = build_node(cfg, j, now_ms())
                return
            problem = {401: KEY_MSG, 404: OLD_MSG}.get(r.status_code)
            if problem is None:
                r.raise_for_status()
                raise ValueError(f"HTTP {r.status_code}")
        except (httpx.HTTPError, ValueError) as e:
            self.misses[i] += 1
            if self.misses[i] == MISSES:
                log.info("house: %s isn't answering (%s)", cfg.name, type(e).__name__)
            if self.misses[i] < MISSES and self.data.nodes[i].online:
                return
        self.data.nodes[i] = self.data.nodes[i].model_copy(update={"online": False, "problem": problem})

    async def poll_nodes(self) -> None:
        await asyncio.gather(*(self._poll_node(i) for i in range(len(self.cfg.homeflix))))
        self._show("nodes")

    # ------------------------------------------------------------ loops

    async def _while_wanted(self, poll, every: float) -> None:  # noqa: ANN001
        loop, last = asyncio.get_running_loop(), None
        while True:
            if "house" not in self.wanted:
                await self._demand_change()
                continue
            due = 0 if last is None else last + every - loop.time()
            if due > 0:
                await self._demand_change(due)
                continue
            last = loop.time()
            await poll()

    async def _demand_change(self, timeout: float | None = None) -> None:
        """Until the page is opened or closed, or `timeout` passes. (Two loops wait here, so the
        base class's single event, which each would clear for the other, doesn't do.)"""
        ev = asyncio.Event()
        self._waiters.add(ev)
        try:
            await asyncio.wait_for(ev.wait(), timeout)
        except asyncio.TimeoutError:
            pass
        finally:
            self._waiters.discard(ev)

    def on_demand(self, topic: str, wanted: bool) -> None:
        super().on_demand(topic, wanted)
        for ev in self._waiters:
            ev.set()

    async def power_loop(self) -> None:
        await self._while_wanted(self.poll_power, POWER_S)

    async def nodes_loop(self) -> None:
        await self._while_wanted(self.poll_nodes, NODES_S)

    async def stop(self) -> None:
        await super().stop()
        if self.client is not None:
            await self.client.aclose()
