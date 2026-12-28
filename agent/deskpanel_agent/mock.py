"""--mock: realistic fake data for every topic (values from the reference screenshots)."""
from __future__ import annotations

import asyncio
import datetime as dt
import math
import random
from collections import deque

from .hub import ActionError, Hub, Progress, now_ms
from .protocol import (
    BestDay, MediaOutput, CalendarData, CalEvent, ClaudeData, ClaudeDay, ClaudeToday, ContribDay,
    Cpu, Disk, GithubData, GithubYear, Gpu, Latency, LatencyHistory, LimitWindow,
    Limits, MediaArt, MediaData, ModelUsage, NetRate, NetworkData,
    HotspotData, HotspotEvent, HouseBattery, HouseData, HouseDownload, HouseNode, Ram, RepoCount, ShortcutsData, SlackData, SlackMsg, SpeedProgress,
    SpeedResult, Speedtest, Streak, SysHistory, SystemData, TileState, Usage, Week,
    ZohoBlock, ZohoData, ZohoTicket, ZohoTimer,
)
from .shortcuts_catalog import BUILTIN_TILES

GB = 1024**3
TRACKS = [
    ("Midnight City Lights", "Synth Dreams", "Neon Skyline", 241),
    ("Low Tide Radio", "Harbor Static", "Salt & Signal", 214),
    ("Paper Planets", "Juno Vale", "Orbit Season", 192),
    ("Afterglow Freeway", "The Night Shift", "Overpass", 265),
]


def _clamp(v: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, v))


def _dur(minutes: float) -> str:
    """"4h 10m" / "2h" / "42m"."""
    h, m = divmod(max(0, round(minutes)), 60)
    return (f"{h}h {m}m" if m else f"{h}h") if h else f"{m}m"


class MockProvider:
    topics = ("system", "network", "claude", "media", "media.art", "hotspot", "house", "slack",
              "github", "gitlab", "shortcuts", "calendar", "zoho", "headphones", "media.beat", "claude.ask")

    def __init__(self) -> None:
        self.r = random.Random(42)
        self.hub: Hub | None = None
        self._task: asyncio.Task | None = None
        t0 = now_ms()
        # system
        self.cpu, self.gpu, self.gpu_temp = 30.0, 48.0, 52.0
        self.ram, self.vram = 18.4, 6.2
        self.down, self.up = 1.8e6, 220e3
        self.cpu_hist = deque((30 + 6 * math.sin(i / 4) for i in range(60)), maxlen=60)
        self.gpu_hist = deque((48 + 7 * math.sin(i / 5) for i in range(60)), maxlen=60)
        self.down_hist = deque((1.8e6 + 0.6e6 * math.sin(i / 3) for i in range(60)), maxlen=60)
        self.up_hist = deque((220e3 + 80e3 * math.sin(i / 4) for i in range(60)), maxlen=60)
        # network
        self.lat_hist = deque((16 + self.r.random() * 3 + (14 if i in (40, 96) else 0) for i in range(120)),
                              maxlen=120)
        self.online_since = t0 - (3 * 86400 + 5 * 3600) * 1000
        self.speed_last = SpeedResult(down_bps=942e6 / 8, up_bps=38e6 / 8, ping_ms=9, at=t0 - 2 * 3600_000)
        self.speed: Speedtest = Speedtest(last=self.speed_last)
        # media
        self.track, self.playing = 0, True
        self.pos_ms, self.pos_at = 75_000, t0
        # hotspot (the roof phone)
        self.hs_score, self.hs_rx, self.hs_bat = 68.0, 18.4e6, 82.0
        # shortcuts
        self.mic_muted, self.sound_muted, self.volume = True, False, 40
        # slack: (minutes ago, channel id, channel, kind, sender, text, thread, unread)
        self.slack = [
            (2, "D01", "Maya Chen", "dm", "Maya Chen", "Are you free for a quick call about the release notes? 10 min max", False, True),
            (9, "C01", "#deploys", "mention", "Jonas Weber", "@you staging is green, can you approve the prod deploy when you get a sec?", False, True),
            (24, "G01", "Priya, Leo", "group", "Leo Martins", "Pushed the new onboarding screens, thoughts welcome", False, True),
            (51, "C02", "#design", "mention", "Priya Nair", "@you I left comments on the settings mockups", True, False),
            (95, "D02", "Sam Okafor", "dm", "Sam Okafor", "Thanks for the review yesterday!", False, False),
            (180, "C03", "#general", "mention", "Ana Ruiz", "@here lunch order closes at 12:30", False, False),
        ]
        self.slack_t0 = t0

        self.actions = {
            "media.play_pause": self._play_pause,
            "media.next": self._next,
            "media.prev": self._prev,
            "media.seek": self._seek,
            "shortcut.run": self._shortcut,
            "speedtest.run": self._speedtest,
            "slack.read": self._slack_read,
            "slack.open": self._slack_read,
            "headphones.mode": self._hp_mode,
            "claude.answer": self._ask_answer,
            "zoho.start": self._zoho_start,
            "zoho.toggle": self._zoho_toggle,
            "zoho.stop": self._zoho_stop,
            "zoho.ticket": self._zoho_ticket,
            "zoho.status": self._zoho_status,
            "zoho.sync": self._zoho_sync,
            "zoho.open": self._zoho_open,
        }
        # zoho: the concept's afternoon. In at 9:12, it's now 2:35 PM, 42 min into #4821.
        day = dt.date.today()
        due = lambda days: (day + dt.timedelta(days=days)).isoformat()  # noqa: E731
        ago = lambda minutes: t0 - round(minutes * 60_000)  # noqa: E731
        self.zoho_in = ago(323)
        prog = dict(status="progress", status_name="In progress", sprint="Sprint 14")
        todo = dict(status="todo", status_name="To do", sprint="Sprint 14")
        self.zoho_tickets = [
            ZohoTicket(id="4821", key="#4821", title="Checkout fails on saved cards", project="Storefront", type="Bug",
                       priority="high", due=due(0), est_min=360, logged_min=205, today_min=83, color="#FFD36E", **prog),
            ZohoTicket(id="4798", key="#4798", title="Export orders to CSV", project="Admin panel", type="Story",
                       priority="medium", due=due(3), est_min=240, logged_min=160, today_min=80, color="#9CF3FF", **prog),
            ZohoTicket(id="4770", key="#4770", title="Slow search on product list", project="Storefront", type="Bug",
                       priority="medium", due=due(4), est_min=180, logged_min=65, today_min=45, color="#C9B6FF", **prog),
            ZohoTicket(id="4835", key="#4835", title="Password reset email not sent", project="Accounts", type="Bug",
                       priority="high", due=due(0), est_min=120, color="#FF9EC4", **todo),
            ZohoTicket(id="4829", key="#4829", title="Add GST field to invoice", project="Billing", type="Story",
                       priority="medium", due=due(3), est_min=180, color="#8CFFB0", **todo),
            ZohoTicket(id="4812", key="#4812", title="Update onboarding copy", project="Website", type="Task",
                       priority="low", due=due(5), est_min=60, color="#FFB37A", **todo),
            ZohoTicket(id="4807", key="#4807", title="Dark mode for reports", project="Admin panel", type="Story",
                       priority="low", due=due(9), est_min=300, color="#B8C4FF", **{**todo, "sprint": "Backlog"}),
        ]
        self.zoho_synced = t0 - 4 * 60_000
        self.zoho_syncing: str | None = None
        self.zoho_blocks = [
            ZohoBlock(start=ago(315), end=ago(235), ticket_id="4798"),
            ZohoBlock(start=ago(225), end=ago(180), ticket_id="4770"),
            ZohoBlock(start=ago(175), end=ago(92), ticket_id="4821"),
            ZohoBlock(start=ago(92), end=ago(54)),  # a break
        ]
        self.zoho_timer: ZohoTimer | None = ZohoTimer(ticket_id="4821", running=True, elapsed_ms=(42 * 60 + 17) * 1000, at=t0)
        self.asks = [
            {"id": "mock1", "kind": "permission", "session": "s1", "project": "buddy app", "tool": "Bash",
             "title": "Run a command", "summary": "flutter test", "detail": "Run the app tests",
             "created_at": t0, "expires_at": t0 + 110_000},
            {"id": "mock2", "kind": "question", "session": "s1", "project": "buddy app", "tool": "AskUserQuestion",
             "title": "Claude has a question", "created_at": t0, "expires_at": t0 + 110_000,
             "questions": [{"question": "Which layout should the shop use?", "header": "Layout", "multiSelect": False,
                            "options": [{"label": "Grid", "description": "Tiles in rows"},
                                        {"label": "List", "description": "One per line"}]}]},
        ]
        self.hp_mode = "nc"

    # -------------------------------------------------------------- lifecycle

    async def start(self, hub: Hub) -> None:
        self.hub = hub
        for fn in (self._pub_ask, self._pub_beat, self._pub_headphones, self._pub_system, self._pub_network, self._pub_claude, self._pub_media,
                   self._pub_art, self._pub_hotspot, self._pub_house, self._pub_slack, self._pub_github, self._pub_gitlab,
                   self._pub_shortcuts, self._pub_calendar, self._pub_zoho):
            fn()
        self._task = asyncio.create_task(self._loop())

    async def stop(self) -> None:
        if self._task:
            self._task.cancel()

    def on_demand(self, topic: str, wanted: bool) -> None:
        pass

    async def _loop(self) -> None:
        n = 0
        while True:
            await asyncio.sleep(1)
            n += 1
            self._tick()
            self._pub_system()
            self._pub_network()
            if n % 5 == 0:
                self._pub_claude()
                self._pub_media()
                self._pub_beat()
                self._pub_hotspot()
                self._pub_house()
                self._pub_shortcuts()
            if n % 60 == 0:
                self._pub_zoho()  # nothing changed; keeps the phone from calling it stale
            if n % 180 == 0:  # a new DM every 3 minutes, to exercise the phone's auto-open
                self.slack_t0 = now_ms()
                self.slack.insert(0, (0, "D01", "Maya Chen", "dm", "Maya Chen", f"Ping #{n // 180}: still around?", False, True))
                del self.slack[12:]
                self._pub_slack()

    def _tick(self) -> None:
        w = lambda v, a, lo, hi: _clamp(v + (self.r.random() - 0.5) * a, lo, hi)  # noqa: E731
        self.cpu = w(self.cpu, 9, 12, 72)
        self.gpu = w(self.gpu, 8, 30, 80)
        self.gpu_temp = _clamp(44 + self.gpu * 0.2 + (self.r.random() - 0.5), 40, 70)
        self.ram = w(self.ram, 0.2, 17.6, 19.6)
        self.vram = w(self.vram, 0.1, 5.8, 6.8)
        self.down = w(self.down, 0.6e6, 0.2e6, 4.2e6)
        self.up = w(self.up, 60e3, 60e3, 480e3)
        self.cpu_hist.append(self.cpu)
        self.down_hist.append(self.down)
        self.up_hist.append(self.up)
        self.gpu_hist.append(self.gpu)
        spike = self.r.random() < 0.03
        self.lat_hist.append(30 + self.r.random() * 10 if spike else 15 + self.r.random() * 4)
        if self.r.random() < 0.2:
            self.hs_score = max(40, min(86, self.hs_score + self.r.uniform(-2, 2)))
            self.hs_rx = max(2e6, min(60e6, self.hs_rx * self.r.uniform(.8, 1.25)))
            self.hs_bat = max(60, min(90, self.hs_bat + self.r.uniform(-.3, .3)))
        if self.playing and self._pos() >= TRACKS[self.track][3] * 1000:
            self._set_track((self.track + 1) % len(TRACKS))

    # -------------------------------------------------------------- publishers

    def _pub_ask(self) -> None:
        self._pub("claude.ask", {"status": "ok", "items": self.asks})

    async def _ask_answer(self, params: dict, progress: Progress) -> dict:
        before = len(self.asks)
        self.asks = [a for a in self.asks if a["id"] != params.get("id")]
        if len(self.asks) == before:
            raise ActionError("bad_request", "Already answered")
        self._pub_ask()
        return {}

    def _pub_beat(self) -> None:
        """A steady 120 BPM while the fake music plays (beats on whole half-seconds)."""
        if not self.playing:
            self._pub("media.beat", {"status": "ok", "live": False, "why": "quiet"})
            return
        now = now_ms()
        self._pub("media.beat", {"status": "ok", "live": True, "bpm": 120.0, "anchor_ms": now - now % 500,
                                 "conf": 0.8, "level": 0.6})

    def _pub_headphones(self) -> None:
        self._pub("headphones", {"status": "ok", "connected": True, "name": "WH-1000XM6", "mode": self.hp_mode,
                                 "battery": 80, "charging": False, "firmware": "3.1.5"})

    async def _hp_mode(self, params: dict, progress: Progress) -> dict:
        if params.get("mode") not in ("nc", "ambient", "off"):
            raise ActionError("bad_request", "mode must be nc, ambient or off")
        self.hp_mode = params["mode"]
        self._pub_headphones()
        return {"mode": self.hp_mode}

    def _pub(self, topic: str, data) -> None:
        assert self.hub
        self.hub.publish(topic, data)

    def _pub_system(self) -> None:
        self._pub("system", SystemData(
            cpu=Cpu(pct=round(self.cpu, 1), model="Ryzen 7 7800X3D 8-Core", cores=8, threads=16,
                    temp_c=round(46 + self.cpu * .25, 1)),
            gpu=Gpu(available=True, pct=round(self.gpu, 1), temp_c=round(self.gpu_temp),
                    model="GeForce RTX 4070", vram_used=int(self.vram * GB), vram_total=12 * GB),
            ram=Ram(used=int(self.ram * GB), total=32 * GB),
            disk=Disk(pct=58.0),
            net=NetRate(down_bps=self.down, up_bps=self.up),
            history=SysHistory(cpu=[round(v, 1) for v in self.cpu_hist],
                               gpu=[round(v, 1) for v in self.gpu_hist],
                               down=[round(v) for v in self.down_hist], up=[round(v) for v in self.up_hist]),
        ))

    def _pub_network(self) -> None:
        hist = list(self.lat_hist)
        last20 = hist[-20:]
        jitter = sum(abs(a - b) for a, b in zip(last20, last20[1:])) / (len(last20) - 1)
        self._pub("network", NetworkData(
            latency=Latency(target="1.1.1.1:443", ms=round(hist[-1], 1), jitter_ms=round(jitter, 1),
                            loss_pct=0.0, history=LatencyHistory(ms=[round(v, 1) for v in hist])),
            online=True, online_since=self.online_since, last_drop=self.online_since,
            usage=Usage(today=int(3.2 * GB), month=int(412.0 * GB)),
            speedtest=self.speed,
        ))

    def _pub_claude(self) -> None:
        now = dt.datetime.now()
        reset5 = int((now + dt.timedelta(hours=2, minutes=12)).timestamp() * 1000)
        sat = now + dt.timedelta(days=(5 - now.weekday()) % 7 or 7)
        reset7 = int(sat.replace(hour=14, minute=1, second=0, microsecond=0).timestamp() * 1000)
        days = [28.4, 6.9, 21.5, 55.3, 43.1, 62.0, 48.2]
        self._pub("claude", ClaudeData(
            limits=Limits(updated_at=now_ms(),
                          five_hour=LimitWindow(used_pct=38.0, resets_at=reset5),
                          seven_day=LimitWindow(used_pct=61.0, resets_at=reset7)),
            today=ClaudeToday(tokens=48_200_000, output_tokens=182_000, messages=214,
                              last_hour_tokens=6_100_000),
            days=[ClaudeDay(date=(now.date() - dt.timedelta(days=6 - i)).isoformat(),
                            tokens=int(v * 1e6)) for i, v in enumerate(days)],
            models_today=[ModelUsage(family="opus", model="claude-opus-5-5", tokens=31_000_000),
                          ModelUsage(family="sonnet", model="claude-sonnet-5-5", tokens=15_100_000),
                          ModelUsage(family="haiku", model="claude-haiku-5-5", tokens=2_100_000)],
        ))

    def _pos(self) -> int:
        if not self.playing:
            return self.pos_ms
        return self.pos_ms + (now_ms() - self.pos_at)

    def _pub_media(self) -> None:
        title, artist, album, length = TRACKS[self.track]
        self._pub("media", MediaData(
            playing=self.playing, source="Spotify", title=title, artist=artist, album=album,
            duration_ms=length * 1000, position_ms=self._pos(), position_at=now_ms(),
            art_id=f"mock-{self.track}", output=MediaOutput(name="WH-1000XM6", kind="bluetooth"),
        ))

    def _pub_art(self) -> None:
        # No real image in mock mode: the app draws its generated fallback artwork.
        self._pub("media.art", MediaArt(art_id=f"mock-{self.track}", b64=None))

    def _pub_hotspot(self) -> None:
        t = now_ms()
        sc = round(self.hs_score)
        ev = [(4, "connectivity", "info", "Internet back after 42 s"),
              (5, "watchdog_action", "warning", "Watchdog: mobile data cycled, internet recovered"),
              (38, "cell_change", "info", "Serving cell changed: PCI 211 to 87 (B40)"),
              (95, "temp_normal", "info", "Battery back to 36 °C"),
              (130, "temp_warning", "warning", "Battery at 41 °C"),
              (300, "charging_resumed", "info", "Charging resumed (below 75%)"),
              (720, "boot", "info", "Phone booted (boot #214, reason: watchdog)"),
              (1440, "agent_start", "info", "Agent started after boot")]
        self._pub("hotspot", HotspotData(
            name="Roof phone", model="samsung SM-M526B · Android 14", online=True,
            last_seen=t - 12_000, updated=t - 20_000, internet=True, net_type="5G NSA", band="B40 + n78",
            operator="Jio 5G", score=sc, grade="excellent" if sc >= 75 else "good" if sc >= 55 else "fair",
            rsrp=-86, sinr=14.5, rsrq=-11, rx_bps=self.hs_rx, tx_bps=self.hs_rx * .18, ping_ms=34,
            loss_pct=0, jitter_ms=4.2, tether_on=True, clients=1, battery_pct=round(self.hs_bat),
            current_ma=-180, charge_status="discharging", plug="usb", charge_note="limit 80%",
            battery_c=37.5, cpu_c=44.0, modem_c=41.5, thermal="Light", heat="ok",
            cycle_used=148.6e9, quota=300e9, today_used=6.2e9, cycle_start="2026-11-05",
            uptime_s=4 * 86400 + 7 * 3600, agent_uptime_s=4 * 86400 + 7 * 3600 - 40, boot_count=214,
            boot_reason="watchdog",
            events=[HotspotEvent(ts=t - m * 60_000, kind=k, severity=sv, message=msg) for (m, k, sv, msg) in ev],
            session_expires=t + 21 * 86400_000,
        ))

    def _pub_house(self) -> None:
        t, gb = now_ms(), 10**9
        self._pub("house", HouseData(
            power_set=True, power_online=True, power_at=t - 25_000, mains=True, cuts_month=4,
            pack=HouseBattery(pct=82, volts=12.1, state="charging", eta_min=100),
            bulb=HouseBattery(pct=64, volts=3.92, state="charging", eta_min=130),
            nodes=[
                HouseNode(name="Homeflix", model="Galaxy Fold", online=True, last_seen=t - 5_000, jellyfin=True,
                          downloader=True, tailscale=True, temp_c=38, battery_pct=85, charging=True,
                          down_bps=5.2e6, up_bps=0.4e6, storage_total=460 * gb, storage_free=338 * gb, films=15,
                          media_bytes=51 * gb, uptime_s=76 * 3600,
                          downloads=[HouseDownload(name="Big Buck Bunny", state="downloading", pct=43, size=int(2.8 * gb),
                                                   left=int(1.6 * gb), down_bps=5.2e6, eta_s=300),
                                     HouseDownload(name="Sintel", size=2 * gb, left=2 * gb),
                                     HouseDownload(name="Tears of Steel", size=3 * gb, left=3 * gb)]),
                HouseNode(name="Homeflix Office", model="CMF Phone", online=True, last_seen=t - 5_000, jellyfin=True,
                          downloader=True, tailscale=True, temp_c=31, battery_pct=100, charging=True,
                          down_bps=2e3, up_bps=1e3, storage_total=228 * gb, storage_free=90 * gb, films=3,
                          media_bytes=4 * gb, uptime_s=5 * 3600),
            ],
        ))

    def _pub_slack(self) -> None:
        msgs = [SlackMsg(id=f"{c}:{self.slack_t0 - m * 60_000}", ts=self.slack_t0 - m * 60_000, channel_id=c,
                         channel=ch, kind=k, sender=who, sender_color=["#E8912D", "#2EB67D", "#36C5F0", "#E01E5A",
                                                                       "#9B6BF2", "#ECB22E"][len(who) % 6],
                         text=txt, thread=th, unread=u)
                for (m, c, ch, k, who, txt, th, u) in self.slack]
        self._pub("slack", SlackData(team="Acme", user="you", unread=sum(m.unread for m in msgs), messages=msgs))

    def _pub_github(self) -> None:
        today = dt.date.today()
        sun = today - dt.timedelta(days=(today.weekday() + 1) % 7)  # start of this week
        first = sun - dt.timedelta(weeks=52)
        r = random.Random(7)
        busy = {1: .35, 2: .3, 3: .15, 4: .35, 5: .6, 6: .75, 7: .5, 8: .45, 9: .55, 10: .8, 11: .85, 12: .3}
        this_w = [0, 75, 68, 48, 58, 32, 0]
        last_w = [0, 28, 14, 20, 24, 10, 5]

        def level(c: int) -> int:
            return 0 if c == 0 else 1 if c < 4 else 2 if c < 9 else 3 if c < 15 else 4

        weeks: list[list[ContribDay]] = []
        for w in range(53):
            col = []
            for d in range(7):
                day = first + dt.timedelta(days=w * 7 + d)
                if day > today:
                    break
                if w == 52:
                    c = this_w[d]
                elif w == 51:
                    c = last_w[d]
                else:
                    p = busy[day.month] * (0.5 if d in (0, 6) else 1)
                    c = math.ceil(r.random() ** 2 * 22) if r.random() < p else 0
                col.append(ContribDay(date=day.isoformat(), count=c, level=level(c)))
            weeks.append(col)
        dow = (today.weekday() + 1) % 7
        this = [v if i <= dow else None for i, v in enumerate(this_w)]
        self._pub("github", GithubData(
            user="octocat", fetched_at=now_ms(),
            year=GithubYear(total=1033, commits=120, private=907, issues=1, weeks=weeks),
            streak=Streak(current=5, longest=10,
                          best_day=BestDay(date=f"{today.year}-11-16", count=75)),
            week=Week(this=this, last=last_w, this_total=281, delta=180),
            top_repos=[RepoCount(name=n, count=c) for n, c in
                       [("pixel-garden", 222), ("tide-engine", 201), ("deskhub", 111), ("lumen-notes", 88)]],
        ))

    def _pub_gitlab(self) -> None:
        # Same shape as GitHub; different, sparser activity so the switch visibly changes.
        today = dt.date.today()
        sun = today - dt.timedelta(days=(today.weekday() + 1) % 7)
        first = sun - dt.timedelta(weeks=52)
        r = random.Random(11)
        weeks = []
        for w in range(53):
            col = []
            for d in range(7):
                day = first + dt.timedelta(days=w * 7 + d)
                if day > today:
                    break
                c = math.ceil(r.random() ** 3 * 35) if r.random() < (0.35 if d not in (0, 6) else 0.1) else 0
                lvl = 0 if c == 0 else 1 if c < 10 else 2 if c < 20 else 3 if c < 30 else 4
                col.append(ContribDay(date=day.isoformat(), count=c, level=lvl))
            weeks.append(col)
        dow = (today.weekday() + 1) % 7
        this_w, last_w = [0, 12, 4, 9, 0, 6, 0], [0, 7, 3, 0, 5, 2, 0]
        self._pub("gitlab", GithubData(
            user="octolab", fetched_at=now_ms(),
            year=GithubYear(total=642, commits=388, private=410, issues=23, prs=31, weeks=weeks),
            streak=Streak(current=2, longest=7, best_day=BestDay(date=f"{today.year}-09-03", count=41)),
            week=Week(this=[v if i <= dow else None for i, v in enumerate(this_w)], last=last_w,
                      this_total=31, delta=14),
            top_repos=[RepoCount(name=n, count=c) for n, c in
                       [("infra-pipelines", 141), ("billing-api", 96), ("design-tokens", 52), ("ops-runbooks", 30)]],
        ))

    def _pub_shortcuts(self) -> None:
        tiles = []
        for t in BUILTIN_TILES:
            t = t.model_copy(deep=True)
            if t.id == "mic.toggle":
                t.state = TileState(active=self.mic_muted)
            elif t.id == "sound.toggle":
                t.state = TileState(active=self.sound_muted)
            elif t.id in ("volume.up", "volume.down"):
                t.state = TileState(detail=f"Volume {self.volume}%")
            tiles.append(t)
        self._pub("shortcuts", ShortcutsData(tiles=tiles, volume_pct=self.volume))

    def _pub_calendar(self) -> None:
        # Mock ICS events relative to now: one finished, one in ~25 min, one later today,
        # three later this week. On the phone these merge with device-calendar events.
        now = dt.datetime.now().replace(second=0, microsecond=0)
        work, personal = ("Work", "#5AA9FF"), ("Personal", "#C18CFF")

        def rel(minutes: int) -> dt.datetime:
            t = now + dt.timedelta(minutes=minutes)
            return t.replace(minute=(t.minute // 5) * 5)

        def on(weekday: int, h: int, m: int) -> dt.datetime:  # next given weekday (Mon=0)
            days = (weekday - now.weekday()) % 7 or 7
            return (now + dt.timedelta(days=days)).replace(hour=h, minute=m)

        ev = [
            ("Team standup", rel(-150), 15, "Zoom", work),
            ("Lunch with Sam", rel(25), 60, "Corner Cafe", personal),
            ("Design review", rel(210), 45, "Google Meet", work),
            ("Filament pickup", on(5, 10, 0), 30, "Maker Supply Co.", personal),
            ("Team standup", on(0, 9, 0), 15, "Zoom", work),
            ("Game night", on(1, 19, 30), 120, "Discord", personal),
        ]
        ms = lambda t: int(t.timestamp() * 1000)  # noqa: E731
        self._pub("calendar", CalendarData(events=[
            CalEvent(id=f"mock-{i}", title=t, start=ms(st), end=ms(st) + mins * 60_000,
                     location=loc, calendar=cal, color=col)
            for i, (t, st, mins, loc, (cal, col)) in enumerate(ev)
        ]))

    # -------------------------------------------------------------- zoho

    def _pub_zoho(self) -> None:
        self._pub("zoho", ZohoData(check_in=self.zoho_in, target_min=480, shift_min=540, break_min=38,
                                   timer=self.zoho_timer, tickets=self.zoho_tickets, blocks=self.zoho_blocks,
                                   syncing=self.zoho_syncing, synced_at=self.zoho_synced))

    ZOHO_STATUSES = [{"id": "s1", "name": "To do", "kind": "todo"}, {"id": "s2", "name": "In progress", "kind": "progress"},
                     {"id": "s3", "name": "QA Review", "kind": "progress"}, {"id": "s4", "name": "Done", "kind": "done"}]

    async def _zoho_ticket(self, params: dict, progress: Progress) -> dict:
        t = self._zoho_ticket_of(params)
        await asyncio.sleep(0.4)  # the real one asks Zoho
        return {"id": t.id, "status_id": "s2" if t.status == "progress" else "s1", "statuses": self.ZOHO_STATUSES,
                "description": f"{t.title}.\n\nSteps to reproduce\n1. Sign in as a customer\n2. Open {t.project}\n"
                               "3. Follow the usual flow\n\nExpected: it works. Actual: it doesn't.",
                "created_at": now_ms() - 5 * 86_400_000, "created_by": "Maya Chen", "owners": ["You", "Jonas Weber"],
                "priority": (t.priority or "none").capitalize(), "start": None, "due": t.due, "points": 3,
                "can_change": True}

    def _zoho_ticket_of(self, params: dict) -> ZohoTicket:
        t = self._zoho_find(params.get("id"))
        if t is None:
            raise ActionError("bad_request", "That ticket isn't in your list any more")
        return t

    async def _zoho_status(self, params: dict, progress: Progress) -> dict:
        t = self._zoho_ticket_of(params)
        to = next((s for s in self.ZOHO_STATUSES if s["id"] == params.get("status_id")), None)
        if to is None:
            raise ActionError("bad_request", "That status isn't in this project's workflow")
        on_timer = self.zoho_timer is not None and self.zoho_timer.ticket_id == t.id
        if on_timer and to["kind"] == "done":
            raise ActionError("bad_request", "Stop the timer on this ticket first")
        await asyncio.sleep(0.4)
        gone = to["id"] in ("s3", "s4")
        if gone:
            self.zoho_tickets.remove(t)
            if on_timer:
                self.zoho_timer = None
        else:
            t.status, t.status_name = to["kind"], to["name"]
        self._pub_zoho()
        return {"message": f"{t.key} moved to {to['name']}", "gone": gone}

    async def _zoho_open(self, params: dict, progress: Progress) -> dict:
        t = self._zoho_ticket_of(params)  # the real one opens the ticket in the laptop's browser
        return {"message": f"Opened {t.key} on the laptop"}

    async def _zoho_sync(self, params: dict, progress: Progress) -> dict:
        if self.zoho_syncing:
            return {"message": "Already syncing"}

        async def run() -> None:
            for name in ("your projects", "Storefront", "Admin panel", "Accounts"):
                self.zoho_syncing = name
                self._pub_zoho()
                await asyncio.sleep(0.8)
            self.zoho_syncing, self.zoho_synced = None, now_ms()
            self._pub_zoho()

        self.zoho_syncing = "your projects"
        self._zoho_sync_task = asyncio.create_task(run())
        return {"message": "Syncing with Zoho"}

    def _zoho_find(self, tid) -> ZohoTicket | None:
        return next((t for t in self.zoho_tickets if t.id == tid), None)

    def _zoho_elapsed(self) -> int:
        tm = self.zoho_timer
        if tm is None:
            return 0
        return tm.elapsed_ms + (now_ms() - tm.at if tm.running else 0)

    def _zoho_log(self) -> tuple[ZohoTicket | None, int]:
        """Stop the timer and log its time to its ticket. Returns (ticket, minutes)."""
        tm = self.zoho_timer
        if tm is None:
            return None, 0
        t, mins = self._zoho_find(tm.ticket_id), round(self._zoho_elapsed() / 60_000)
        if t and mins > 0:
            t.today_min += mins
            t.logged_min += mins
            self.zoho_blocks.append(ZohoBlock(start=now_ms() - mins * 60_000, end=now_ms(), ticket_id=t.id))
        self.zoho_timer = None
        return t, mins

    async def _zoho_start(self, params: dict, progress: Progress) -> dict:
        t = self._zoho_find(params.get("id"))
        if t is None:
            raise ActionError("bad_request", "That ticket isn't in your list any more")
        if self.zoho_timer and self.zoho_timer.ticket_id == t.id:
            return await self._zoho_toggle(params, progress)
        was, mins = self._zoho_log()
        t.status, t.status_name = "progress", "In progress"
        self.zoho_timer = ZohoTimer(ticket_id=t.id, running=True, elapsed_ms=0, at=now_ms())
        self._pub_zoho()
        started = f"Timer started on {t.key}"
        return {"message": f"Logged {_dur(mins)} to {was.key}. {started}" if was else started}

    async def _zoho_toggle(self, params: dict, progress: Progress) -> dict:
        tm = self.zoho_timer
        if tm is None:
            raise ActionError("bad_request", "No timer to pause. Press play on a ticket")
        self.zoho_timer = ZohoTimer(ticket_id=tm.ticket_id, running=not tm.running,
                                    elapsed_ms=self._zoho_elapsed(), at=now_ms())
        self._pub_zoho()
        return {"message": "Timer paused" if tm.running else "Timer resumed"}

    async def _zoho_stop(self, params: dict, progress: Progress) -> dict:
        t, mins = self._zoho_log()
        if t is None:
            raise ActionError("bad_request", "No timer is running")
        self._pub_zoho()
        return {"message": f"Logged {_dur(mins)} to {t.key}"}

    # -------------------------------------------------------------- actions

    def _set_track(self, i: int) -> None:
        self.track = i
        self.pos_ms, self.pos_at = 0, now_ms()
        self._pub_media()
        self._pub_art()

    async def _play_pause(self, params: dict, progress: Progress) -> dict:
        self.pos_ms, self.pos_at = self._pos(), now_ms()
        self.playing = not self.playing
        self._pub_media()
        self._pub_beat()
        return {"playing": self.playing}

    async def _next(self, params: dict, progress: Progress) -> None:
        self._set_track((self.track + 1) % len(TRACKS))

    async def _prev(self, params: dict, progress: Progress) -> None:
        if self._pos() > 5000:
            self.pos_ms, self.pos_at = 0, now_ms()
            self._pub_media()
        else:
            self._set_track((self.track - 1) % len(TRACKS))

    async def _seek(self, params: dict, progress: Progress) -> None:
        pos = params.get("position_ms")
        if not isinstance(pos, int) or pos < 0:
            raise ActionError("bad_request", "position_ms must be a non-negative integer")
        self.pos_ms, self.pos_at = min(pos, TRACKS[self.track][3] * 1000), now_ms()
        self._pub_media()

    async def _shortcut(self, params: dict, progress: Progress) -> dict:
        sid = params.get("id")
        if sid == "mic.toggle":
            self.mic_muted = not self.mic_muted
        elif sid == "sound.toggle":
            self.sound_muted = not self.sound_muted
        elif sid == "volume.up":
            self.volume, self.sound_muted = min(100, self.volume + 10), False
        elif sid == "volume.down":
            self.volume, self.sound_muted = max(0, self.volume - 10), False
        elif sid not in {t.id for t in BUILTIN_TILES}:
            raise ActionError("forbidden", f"{sid!r} is not an allowed shortcut")
        self._pub_shortcuts()
        return {"id": sid}

    async def _speedtest(self, params: dict, progress: Progress) -> dict:
        if self.speed.state == "running":
            raise ActionError("busy", "A speed test is already running")
        self.speed = Speedtest(state="running", last=self.speed_last,
                               progress=SpeedProgress(phase="ping", pct=0))
        self._pub_network()
        steps = 40
        for i in range(1, steps + 1):
            await asyncio.sleep(0.2)
            p = i / steps
            phase = "ping" if p < 0.1 else "download" if p < 0.6 else "upload"
            down = 920e6 / 8 * min(1, p / 0.3) + self.r.uniform(-4e6, 4e6) if p >= 0.1 else None
            up = 38e6 / 8 * min(1, (p - 0.6) / 0.25) if p >= 0.6 else None
            self.speed.progress = SpeedProgress(phase=phase, pct=round(p * 100), down_bps=down, up_bps=up)
            await progress(self.speed.progress.model_dump(mode="json"))
            self._pub_network()
        self.speed_last = SpeedResult(down_bps=936e6 / 8, up_bps=39e6 / 8, ping_ms=8, at=now_ms())
        self.speed = Speedtest(last=self.speed_last)
        self._pub_network()
        return self.speed_last.model_dump(mode="json")

    async def _slack_read(self, params: dict, progress: Progress) -> dict:
        mid, cid, every = params.get("id"), params.get("channel_id"), params.get("all")
        t0 = self.slack_t0
        self.slack = [(m, c, ch, k, who, txt, th, u and not (every or c == cid or f"{c}:{t0 - m * 60_000}" == mid))
                      for (m, c, ch, k, who, txt, th, u) in self.slack]
        self._pub_slack()
        return {"message": "Opened in Slack"} if cid and not mid else {}
