"""`zoho` topic: the running timer, time logged today, time in the office and my To do /
In progress tickets (shared/protocol.md).

Two sources, each optional:
- **Zoho Sprints** (`deskpanel-agent zoho-login`): my open tickets across every project, the
  time I logged today and my item timer; the phone's play / pause / stop buttons drive Zoho's own
  timer, and stopping it makes Zoho write the time log.
- **CSAP Suite attendance** (`deskpanel-agent csap-login`): today's punches → time in the office.

How often Zoho is asked (it allows 30 calls a minute, shared with the CSAP timer app):
- my running timer every minute (paused ones every 5 minutes), and right after a button press;
- today's logs every 5 minutes for the projects I have open tickets in;
- the projects I have tickets in every 10 minutes, and every project once an hour (statuses,
  priorities and item types once a day). The page's Sync button asks for a full read now.
Background reads are paced at 18 a minute at most, which is what makes a full read take a couple
of minutes; Zoho itself has not been the one slowing it.
Nothing is asked while no screen shows the page. The last ticket list is kept in the Store so a
restart shows it at once.
"""
from __future__ import annotations

import asyncio
import datetime as dt
import json
import logging
import re
import time
from dataclasses import asdict, dataclass, field

import httpx

from ..config import CsapCfg, ZohoCfg
from ..hub import ActionError, Progress, now_ms
from ..protocol import TopicData, ZohoData, ZohoTicket, ZohoTimer
from ..storage import Store
from ..zoho_sprints import (
    ALREADY_RUNNING, UNDER_A_MINUTE, Item, Project, Sprints, Timer, ZohoError,
)
from .base import BaseProvider, run_cmd
from .csap import EXPIRED_MSG as CSAP_EXPIRED, Attendance, CsapAuthError, fetch_attendance, fetch_check_in

log = logging.getLogger(__name__)

CACHE_KEY = "zoho.cache"
TIMER_S, LOGS_S, SWEEP_S, ATTENDANCE_S = 60, 5 * 60, 10 * 60, 60
FULL_EVERY = 6            # every sixth sweep reads every project, the others only mine
META_S = 24 * 3600
PAUSED_EVERY = 5          # timer polls between looks at my paused timers
AFTER_STOP_S = 20         # Zoho needs a moment to write the log of a stopped timer
COLORS = ["#FFD36E", "#9CF3FF", "#C9B6FF", "#FF9EC4", "#8CFFB0", "#FFB37A", "#B8C4FF"]

SETUP_MSG = ("Run `deskpanel-agent zoho-login` on the laptop to show your timer and tickets, and "
             "`deskpanel-agent csap-login` for your time in the office.")
SIGNIN_MSG = "The Zoho sign-in stopped working. Run `deskpanel-agent zoho-login` on the laptop again."


def dur(minutes: float) -> str:
    """"4h 10m" / "2h" / "42m"."""
    h, m = divmod(max(0, round(minutes)), 60)
    return (f"{h}h {m}m" if m else f"{h}h") if h else f"{m}m"


def priority(name: str | None) -> str | None:
    n = (name or "").lower()
    if any(w in n for w in ("high", "critical", "urgent", "blocker")):
        return "high"
    if any(w in n for w in ("medium", "normal", "moderate")):
        return "medium"
    return "low" if "low" in n else None


@dataclass
class Meta:
    statuses: dict[str, tuple[str, int, int]] = field(default_factory=dict)  # id → (name, type, order)
    priorities: dict[str, str] = field(default_factory=dict)
    types: dict[str, str] = field(default_factory=dict)
    prefixes: dict[str, str] = field(default_factory=dict)  # item type → the I of "I521" in addresses
    sprints: dict[str, str] = field(default_factory=dict)  # id → name, refreshed with every sweep
    backlog: str | None = None  # the project's backlog container
    at: float = 0.0  # when the statuses, priorities and types were read (time.time())


class ZohoCollector(BaseProvider):
    topics = ("zoho",)

    def __init__(self, store: Store, zoho: ZohoCfg, csap: CsapCfg, *, http: httpx.AsyncClient | None = None,
                 api: Sprints | None = None, now=now_ms, opener=None):
        super().__init__()
        self._opener = opener or (lambda url: run_cmd("open", url))  # the Mac's default browser
        self.site: tuple[str, str] | None = None  # the workspace on the web: (base address, name)
        self.store, self.cfg, self.csap, self.now = store, zoho, csap, now
        self.http, self.api = http, api
        self.team, self.user = zoho.team_id or "", zoho.user_id or ""
        self.skip = {s.strip().lower() for s in zoho.skip_statuses}
        # attendance
        self.att: Attendance | None = None
        # sprints
        self.projects: dict[str, Project] = {}
        self.meta: dict[str, Meta] = {}
        self.items: dict[str, Item] = {}                    # my open tickets, by item id
        self.logs: dict[str, tuple[str, dict[str, int]]] = {}  # project → (day, item id → ms I logged)
        # A timer just stopped from here: its time counts at once, until Zoho's own log shows up in
        # a read. item id → (project, ms, what Zoho had for the item today before, when stopped).
        self.just_logged: dict[str, tuple[str, int, int, int]] = {}
        self.timer: Timer | None = None
        self.global_timers = True                           # False once Zoho refuses the "my timers" list
        self.problem: str | None = None
        self.syncing: str | None = None                     # the project being read right now
        self.synced_at: int | None = None
        self._polls = 0
        self._sweeps = 0
        self._kick = asyncio.Event()
        self._sync_now = asyncio.Event()
        self._later: set[asyncio.Task] = set()
        self._cached: dict | None = None
        self.actions = {"zoho.start": self._start, "zoho.toggle": self._toggle, "zoho.stop": self._stop,
                        "zoho.ticket": self._ticket, "zoho.status": self._status, "zoho.sync": self._sync,
                        "zoho.open": self._open_page}

    @property
    def zoho_on(self) -> bool:
        c = self.cfg
        return bool(c.client_id and c.client_secret and c.refresh_token and c.team_id and c.user_id)

    @property
    def csap_on(self) -> bool:
        return bool(self.csap.token)

    # ------------------------------------------------------------------ lifecycle

    async def setup(self) -> None:
        if not (self.zoho_on or self.csap_on):
            self.publish("zoho", TopicData(status="unconfigured", message=SETUP_MSG))
            return
        if self.http is None:
            self.http = httpx.AsyncClient(headers={"User-Agent": "DeskPanel"})
        if self.zoho_on and self.api is None:
            self.api = Sprints(self.http, self.cfg.client_id, self.cfg.client_secret, self.cfg.refresh_token)
        if self.zoho_on and self._restore(self.store.get(CACHE_KEY)):
            self.publish("zoho", self.snapshot())  # the last list, at once; the timer and today's numbers follow
            return
        self.publish("zoho", TopicData(status="starting") if self.zoho_on else self.snapshot())

    def _restore(self, cached) -> bool:
        """Picks up where the last run stopped: its projects, statuses and my tickets, so the
        page is complete (and its buttons work) while Zoho is read again."""
        if not isinstance(cached, dict) or cached.get("v") != 2:
            return False
        try:
            projects = {p["id"]: Project(**p) for p in cached["projects"]}
            # saved before backlogs were read (no "backlog" key): at 0, so it is all read again
            complete = all("backlog" in m for m in cached["meta"].values())
            meta = {pid: Meta({k: (str(v[0]), int(v[1]), int(v[2])) for k, v in m["statuses"].items()},
                              dict(m["priorities"]), dict(m["types"]), dict(m.get("prefixes") or {}),
                              dict(m["sprints"]), m.get("backlog"),
                              at=float(m.get("at") or 0) if complete else 0.0)
                    for pid, m in cached["meta"].items()}
            items = {i["id"]: Item(**{**i, "owners": tuple(i["owners"])}) for i in cached["items"]}
            logs = {pid: (str(v[0]), {str(k): int(ms) for k, ms in v[1].items()})
                    for pid, v in (cached.get("logs") or {}).items()}
        except (KeyError, TypeError, ValueError, IndexError, AttributeError):
            return False
        self.projects, self.meta, self.items, self.logs = projects, meta, items, logs
        self.synced_at = cached.get("synced_at") if isinstance(cached.get("synced_at"), int) else None
        self._cached = cached
        # Everything is already on screen, so the first read is the quick one (my projects only);
        # the read of every project follows on the next round.
        self._sweeps = FULL_EVERY - 1 if items and complete else 0
        return bool(items)

    def loops(self) -> list[str]:
        return ([*(["run_attendance"] if self.csap_on else []),
                 *(["run_timer", "run_tickets", "run_logs"] if self.zoho_on else [])])

    async def stop(self) -> None:
        await super().stop()
        for t in self._later:
            t.cancel()

    async def _watched(self) -> None:
        """Waits until a screen shows the page."""
        while "zoho" not in self.wanted:
            self.demand.clear()
            await self.demand.wait()

    def _failed(self, what: str, e: ZohoError, *, timer: bool = False) -> None:
        """A background read failed: only a refused sign-in changes what the phone shows. (Zoho
        answering the timer calls with its own 77xx / 76xx codes means "not for this account",
        which is not a reason to hide the tickets.)"""
        if e.kind == "auth" and not (timer and (e.code or "").isdigit()):
            self.problem = SIGNIN_MSG
            self._publish()
        log.warning("zoho: %s failed (%s%s)", what, e.kind, f" {e.code}" if e.code else "")

    # ------------------------------------------------------------------ attendance

    async def run_attendance(self) -> None:
        first: tuple[str, int | None] = ("", None)  # the day, and its first check-in
        n = 0
        while True:
            await self._watched()
            try:
                day = self._day()
                # the first check-in: asked for until there is one, then every 15 minutes
                if first[0] != day or first[1] is None or n % 15 == 0:
                    first = (day, await fetch_check_in(self.http, self.csap.token, day))
                n += 1
                self.att = await fetch_attendance(self.http, self.csap.token, self.now(), first[1])
            except CsapAuthError:
                log.warning("csap: %s", CSAP_EXPIRED)
                self.att = None
                self._publish()
                return
            except (httpx.HTTPError, ValueError) as e:
                log.warning("csap: attendance read failed (%s)", type(e).__name__)
            self._publish()
            await asyncio.sleep(ATTENDANCE_S)

    # ------------------------------------------------------------------ tickets

    async def run_tickets(self) -> None:
        while True:
            await self._watched()
            asked = self._sync_now.is_set()
            self._sync_now.clear()
            try:
                await self.sweep(full=asked or self._sweeps % FULL_EVERY == 0)
                self._sweeps += 1
                wait = SWEEP_S
            except ZohoError as e:
                self._failed("ticket sweep", e)
                wait = 5 * 60
            finally:
                if self.syncing is not None:
                    self.syncing = None
                    self._publish()
            try:  # the next sweep, or sooner when the page's Sync button is pressed
                await asyncio.wait_for(self._sync_now.wait(), wait)
            except asyncio.TimeoutError:
                pass

    def _open(self, item: Item) -> bool:
        """Shown on the page: not closed, and not in a status the config leaves out (QA Review)."""
        st = self.meta.get(item.project_id, Meta()).statuses.get(item.status_id or "")
        return st is None or (st[1] != 1 and st[0].strip().lower() not in self.skip)

    async def sweep(self, full: bool = True) -> None:
        """My tickets in each project's upcoming and active sprints and its backlog, and what I
        logged there today. [full] reads every project; otherwise only those I have tickets in.
        Projects that had open tickets last time go first."""
        api = self.api
        assert api is not None
        had = {i.project_id for i in self.items.values()}
        if full or not self.projects:
            self.syncing = "your projects"
            self._publish()
            self.projects = {p.id: p for p in await api.projects(self.team)}
            full = True
        todo = [p for p in self.projects.values() if full or p.id in had]
        for p in sorted(todo, key=lambda p: p.id not in had):
            self.syncing = p.name
            self._publish()
            try:
                meta = self.meta.get(p.id)
                if meta is None or time.time() - meta.at > META_S:
                    types, prefixes = await api.item_types(self.team, p.id)
                    meta = Meta(await api.statuses(self.team, p.id), await api.priorities(self.team, p.id),
                                types, prefixes, backlog=await api.backlog_id(self.team, p.id), at=time.time())
                    self.meta[p.id] = meta
                meta.sprints = await api.sprints(self.team, p.id)
                containers = dict.fromkeys([*meta.sprints, meta.backlog, p.backlog_id, p.board_id])
                mine: dict[str, Item] = {}
                for c in containers:
                    if c is None:
                        continue
                    try:
                        rows = await api.items(self.team, p.id, c, self.user)
                    except ZohoError as e:
                        if e.kind not in ("permission", "validation"):
                            raise
                        # the owner filter wasn't accepted: read them all and keep mine
                        rows = [i for i in await api.items(self.team, p.id, c, None) if self.user in i.owners]
                    mine.update({i.id: i for i in rows})
                self.items = {k: v for k, v in self.items.items() if v.project_id != p.id}
                self.items.update({k: v for k, v in mine.items() if self._open(v)})
                if mine:
                    await self._read_logs(p.id)
                log.info("zoho: %s: %d open of %d tickets of yours", p.name,
                         sum(1 for i in mine.values() if self._open(i)), len(mine))
            except ZohoError as e:
                if e.kind in ("auth", "throttle", "network"):
                    raise
                log.warning("zoho: skipped a project (%s%s)", e.kind, f" {e.code}" if e.code else "")
                continue
            self.problem = None
            self._publish()
        gone = {i for i, v in self.items.items() if v.project_id not in self.projects}
        for i in gone:
            del self.items[i]
        self.syncing, self.synced_at = None, self.now()
        self._publish()

    # ------------------------------------------------------------------ today's logs

    def _day(self) -> str:
        return dt.datetime.fromtimestamp(self.now() / 1000).date().isoformat()

    async def _read_logs(self, project: str) -> None:
        assert self.api is not None
        day = self._day()
        mine: dict[str, int] = {}
        seen: set[str] = set()
        for l in await self.api.logs(self.team, project, day):
            if l.owner == self.user and l.date == day and l.id not in seen:
                seen.add(l.id)
                mine[l.item_id or ""] = mine.get(l.item_id or "", 0) + l.ms
        self.logs[project] = (day, mine)
        for item_id, (pid, ms, before, at) in list(self.just_logged.items()):
            # Zoho's own log has arrived (the item's total grew by about that much), or it never
            # will (ten minutes on): either way stop adding the time here, so it isn't counted twice
            if pid == project and (mine.get(item_id, 0) >= before + ms - 60_000 or self.now() - at > 600_000):
                del self.just_logged[item_id]

    async def run_logs(self) -> None:
        while True:
            await asyncio.sleep(LOGS_S)
            await self._watched()
            try:
                active = {i.project_id for i in self.items.values()}
                if self.timer and self.timer.project_id:
                    active.add(self.timer.project_id)
                for p in sorted(active):
                    await self._read_logs(p)
                self._publish()
            except ZohoError as e:
                self._failed("log read", e)

    # ------------------------------------------------------------------ the timer

    async def run_timer(self) -> None:
        while True:
            await self._watched()
            self._kick.clear()
            try:
                await self.refresh_timer()
            except ZohoError as e:
                self._failed("timer read", e, timer=True)
            try:
                await asyncio.wait_for(self._kick.wait(), TIMER_S)
            except asyncio.TimeoutError:
                pass

    def _mine(self, t: Timer) -> bool:
        return t.owner is not None and t.owner in (self.user, self.cfg.zuid)

    def _place(self, t: Timer) -> Timer:
        """Fills in a timer's ticket and project from my list when Zoho's row leaves them out
        (the "my timers" rows carry the ticket's number and name, not its ids)."""
        if t.item_id in self.items:
            t.project_id = t.project_id or self.items[t.item_id].project_id
            return t
        if t.item_id is None and t.number:
            same = [i for i in self.items.values() if i.number == t.number]
            if len(same) > 1 and t.prefix:
                want = t.prefix.rstrip("-").lower()
                same = [i for i in same if (self.projects.get(i.project_id, Project("", "")).prefix or "")
                        .rstrip("-").lower() == want] or same
            if len(same) > 1 and t.name:
                same = [i for i in same if i.name == t.name] or same
            if len(same) == 1:
                t.item_id, t.project_id = same[0].id, same[0].project_id
        return t

    async def _find_timer(self) -> Timer | None:
        """The timer to show: my running one (the newest), else my most recently paused one."""
        api, had = self.api, self.timer
        assert api is not None
        n, self._polls = self._polls, self._polls + 1
        look_at_paused = n % PAUSED_EVERY == 0 or (had is not None and not had.paused)
        if self.global_timers:
            try:
                running = await api.my_timers(self.team, self.user, paused=False)
                if running:
                    return max(running, key=lambda t: t.start_ms or 0)
                if had is not None and had.paused and not look_at_paused:
                    return had
                if not look_at_paused:
                    return None
                paused = await api.my_timers(self.team, self.user, paused=True)
                return max(paused, key=lambda t: t.paused_on or 0) if paused else None
            except ZohoError as e:
                if e.kind not in ("permission", "validation", "not_found", "malformed") and e.code not in ("7700", "7601"):
                    raise
                log.warning("zoho: the timer list isn't available (%s); reading timers per ticket", e.kind)
                self.global_timers = False
        # Fallback: the timers on my open tickets, a project at a time (more calls, so half as often).
        if n % 2 and had is not None:
            return had
        by_project: dict[str, list[str]] = {}
        for i in self.items.values():
            by_project.setdefault(i.project_id, []).append(i.id)
        found: list[Timer] = []
        for project, ids in by_project.items():
            for at in range(0, len(ids), 25):
                found += [t for t in await api.item_timers(self.team, project, ids[at:at + 25]) if self._mine(t)]
        running = [t for t in found if not t.paused]
        if running:
            return max(running, key=lambda t: t.start_ms or 0)
        return max(found, key=lambda t: t.paused_on or 0) if found else None

    async def refresh_timer(self) -> None:
        had = self.timer
        found = await self._find_timer()
        self.timer = None if found is None else self._place(found)
        self.problem = None
        if had is not None and (self.timer is None or self.timer.id != had.id) and had.project_id:
            # stopped somewhere else (the website, the phone app): Zoho has written its log
            self._soon(self._after_stop(had.project_id))
        self._publish()

    def _soon(self, coro) -> None:
        t = asyncio.create_task(coro)
        self._later.add(t)
        t.add_done_callback(self._later.discard)

    async def _after_stop(self, project: str) -> None:
        await asyncio.sleep(AFTER_STOP_S)
        try:
            await self._read_logs(project)
        except ZohoError as e:
            self._failed("log read", e)
        self._publish()

    # ------------------------------------------------------------------ the phone's buttons

    def _ready(self) -> Sprints:
        if not self.zoho_on or self.api is None:
            raise ActionError("unconfigured", "Zoho isn't connected. Run `deskpanel-agent zoho-login` on the laptop")
        if not self.cfg.timer_control:
            raise ActionError("forbidden", "Changing Zoho from the phone is turned off on the laptop")
        return self.api

    def _current(self) -> Timer:
        t = self.timer
        if t is None:
            raise ActionError("bad_request", "No timer is running. Press play on a ticket")
        if not (t.item_id and t.project_id):
            raise ActionError("failed", "This timer is on a ticket that isn't in your list. Use Zoho Sprints for it")
        return t

    def _refused(self, e: ZohoError) -> ActionError:
        self._kick.set()  # whatever happened, read the timer again
        text = {"network": "Couldn't reach Zoho. Check the laptop's internet",
                "throttle": "Zoho is busy. Try again in a minute",
                "auth": "Zoho refused the timer call for this account"}.get(e.kind) or e.message or "Zoho refused that"
        return ActionError("failed", text)

    def _label(self, t: Timer) -> str:
        item = self.items.get(t.item_id or "")
        return f"#{item.number if item else t.number or '?'}"

    async def _stop_current(self) -> str:
        """Stops the timer; Zoho logs its time. Returns what to tell the phone ("" = nothing logged)."""
        api, t, now = self._ready(), self._current(), self.now()
        body = await api.timer_action(self.team, t.project_id, t.item_id, t.id, "stop", now)
        minutes = t.elapsed(now) // 60_000  # Zoho rounds down to whole minutes
        self.timer = None
        if minutes < 1 or UNDER_A_MINUTE.search(str(body.get("message") or "")):
            return ""
        day, by_item = self.logs.get(t.project_id, ("", {}))
        before = by_item.get(t.item_id, 0) if day == self._day() else 0
        pending = self.just_logged.get(t.item_id)
        self.just_logged[t.item_id] = (t.project_id, (pending[1] if pending else 0) + minutes * 60_000,
                                       pending[2] if pending else before, now)
        self._soon(self._after_stop(t.project_id))
        return f"Logged {dur(minutes)} to {self._label(t)}"

    async def _start(self, params: dict, progress: Progress) -> dict:
        api = self._ready()
        item = self._item(params)
        if self.timer is not None and self.timer.item_id == item.id:
            return await self._toggle(params, progress)
        try:
            logged = await self._stop_current() if self.timer is not None else ""
            now = self.now()
            timer: Timer | None = None
            try:
                tid = await api.start_timer(self.team, item.project_id, item.id, now)
                if tid:
                    timer = Timer(id=tid, item_id=item.id, project_id=item.project_id, owner=self.user,
                                  name=item.name, number=item.number, start_ms=now)
            except ZohoError as e:
                if not (ALREADY_RUNNING.search(e.message) or e.unclear):
                    raise
            if timer is None:
                # Zoho has (or may have) a timer on this ticket already: take my own one over
                own = [t for t in await api.item_timers(self.team, item.project_id, [item.id], user=True) if self._mine(t)]
                if not own:
                    raise ActionError("failed", "Zoho didn't start the timer. Try again")
                timer = max(own, key=lambda t: t.start_ms or 0)
                if timer.paused:
                    await api.timer_action(self.team, item.project_id, item.id, timer.id, "resume", now)
                    timer.paused_ms += max(0, now - (timer.paused_on or now))
                    timer.paused, timer.paused_on = False, None
            self.timer = timer
            await self._to_in_progress(item)
        except ZohoError as e:
            self._publish()
            raise self._refused(e) from None
        self._publish()
        started = f"Timer started on #{item.number}"
        return {"message": f"{logged}. {started}" if logged else started}

    async def _to_in_progress(self, item: Item) -> None:
        """A To do ticket moves to In progress when its timer starts. Never fails the start."""
        statuses = self.meta.get(item.project_id, Meta()).statuses
        st = statuses.get(item.status_id or "")
        if not self.cfg.move_to_in_progress or st is None or st[1] != 0:
            return
        going = sorted((s for s in statuses.items() if s[1][1] == 2 and s[1][0].strip().lower() not in self.skip),
                       key=lambda s: (re.search(r"in[\s-]?progress", s[1][0], re.I) is None, s[1][2]))
        if not going or self.api is None:
            return
        try:
            await self.api.set_status(self.team, item, going[0][0])
            item.status_id = going[0][0]
        except ZohoError as e:
            log.warning("zoho: couldn't move the ticket to In progress (%s)", e.kind)

    async def _toggle(self, params: dict, progress: Progress) -> dict:
        api, t, now = self._ready(), self._current(), self.now()
        try:
            if t.paused:
                await api.timer_action(self.team, t.project_id, t.item_id, t.id, "resume", now)
                t.paused_ms += max(0, now - (t.paused_on or now))
                t.paused, t.paused_on = False, None
            else:
                await api.timer_action(self.team, t.project_id, t.item_id, t.id, "pause", now)
                t.paused, t.paused_on = True, now
        except ZohoError as e:
            raise self._refused(e) from None
        self._publish()
        return {"message": "Timer paused" if t.paused else "Timer resumed"}

    async def _stop(self, params: dict, progress: Progress) -> dict:
        self._ready()
        try:
            logged = await self._stop_current()
        except ZohoError as e:
            raise self._refused(e) from None
        self._publish()
        return {"message": logged or "Timer stopped. Under a minute, so nothing was logged"}

    # ------------------------------------------------------------------ reading and changing a ticket

    def _item(self, params: dict) -> Item:
        item = self.items.get(str(params.get("id")))
        if item is None:
            raise ActionError("bad_request", "That ticket isn't in your list any more")
        return item

    def _statuses(self, item: Item) -> list[dict]:
        """What the ticket can be moved to: the project's statuses as open, in progress, done
        ("In progress" itself before the other in-progress ones), then in Zoho's own order."""
        kinds = {0: "todo", 2: "progress", 1: "done"}
        statuses = self.meta.get(item.project_id, Meta()).statuses

        def order(s: tuple[str, tuple[str, int, int]]) -> tuple:
            name, kind, zoho_order = s[1]
            return ({0: 0, 2: 1, 1: 2}[kind], re.search(r"in[\s-]?progress", name, re.I) is None, zoho_order)

        return [{"id": sid, "name": name, "kind": kinds[kind]}
                for sid, (name, kind, _o) in sorted(statuses.items(), key=order)]

    async def _ticket(self, params: dict, progress: Progress) -> dict:
        """A ticket in full, read from Zoho now: its description, people, dates and statuses."""
        if not self.zoho_on or self.api is None:
            raise ActionError("unconfigured", "Zoho isn't connected. Run `deskpanel-agent zoho-login` on the laptop")
        item = self._item(params)
        try:
            d = await self.api.item_details(self.team, item)
        except ZohoError as e:
            raise self._refused(e) from None
        if d["status_id"] and d["status_id"] != item.status_id:  # changed on the website since the last sweep
            item.status_id = d["status_id"]
            if not self._open(item):
                self.items.pop(item.id, None)
            self._publish()
        if d["due"] != item.due:
            item.due = d["due"]
            self._publish()
        meta = self.meta.get(item.project_id, Meta())
        return {**d, "id": item.id, "priority": meta.priorities.get(item.priority_id or "") or None,
                "statuses": self._statuses(item), "can_change": self.cfg.timer_control}

    async def _status(self, params: dict, progress: Progress) -> dict:
        api, item = self._ready(), self._item(params)
        target = next((s for s in self._statuses(item) if s["id"] == str(params.get("status_id"))), None)
        if target is None:
            raise ActionError("bad_request", "That status isn't in this project's workflow")
        if target["id"] == item.status_id:
            return {"message": f"#{item.number} is already in {target['name']}"}
        if self.timer is not None and self.timer.item_id == item.id and target["kind"] == "done":
            raise ActionError("bad_request", "Stop the timer on this ticket first")
        try:
            await api.set_status(self.team, item, target["id"])
        except ZohoError as e:
            raise self._refused(e) from None
        item.status_id = target["id"]
        if not self._open(item):
            self.items.pop(item.id, None)  # done, or in a status that stays off the page
        self._publish()
        return {"message": f"#{item.number} moved to {target['name']}", "gone": item.id not in self.items}

    async def _open_page(self, params: dict, progress: Progress) -> dict:
        """Opens the ticket's page on the Zoho website, in the laptop's browser."""
        if not self.zoho_on or self.api is None:
            raise ActionError("unconfigured", "Zoho isn't connected. Run `deskpanel-agent zoho-login` on the laptop")
        item = self._item(params)
        try:
            if self.site is None:
                self.site = await self.api.site(self.team)
            if not getattr(self.projects.get(item.project_id), "number", None):
                self.projects = {p.id: p for p in await self.api.projects(self.team)}
        except ZohoError as e:
            raise self._refused(e) from None
        project = self.projects.get(item.project_id)
        prefix = self.meta.get(item.project_id, Meta()).prefixes.get(item.type_id or "") or "I"
        base, name = self.site or ("", "")
        # every part goes into an address handed to `open`: only what an address of Zoho's has
        if not (re.fullmatch(r"https://sprints\.zoho\.(in|com|eu|jp|com\.au|sa|ca)", base)
                and re.fullmatch(r"[A-Za-z0-9._-]{1,64}", name) and project and (project.number or "").isdigit()
                and re.fullmatch(r"[A-Za-z]{1,4}", prefix) and item.number.isdigit()):
            raise ActionError("failed", "Couldn't work out this ticket's address on Zoho")
        url = f"{base}/workspace/{name}#P{project.number}/itemdetails/{prefix}{item.number}/details"
        rc, _out = await self._opener(url)
        if rc != 0:
            raise ActionError("failed", "The laptop couldn't open its browser")
        return {"message": f"Opened #{item.number} on the laptop", "url": url}

    async def _sync(self, params: dict, progress: Progress) -> dict:
        """The page's Sync button: read every project's tickets, the timer and today's logs now."""
        if not self.zoho_on:
            raise ActionError("unconfigured", "Zoho isn't connected. Run `deskpanel-agent zoho-login` on the laptop")
        if self.syncing is not None:
            return {"message": "Already syncing"}
        self._sync_now.set()
        self._kick.set()
        return {"message": "Syncing with Zoho"}

    # ------------------------------------------------------------------ what the phone gets

    def snapshot(self) -> ZohoData | TopicData:
        if self.problem:
            return TopicData(status="error", message=self.problem)
        now, day, cur, att = self.now(), self._day(), self.timer, self.att
        logged: dict[str, int] = {item_id: ms for item_id, (_p, ms, _b, _at) in self.just_logged.items()}
        for d, by_item in self.logs.values():
            if d == day:
                for item_id, ms in by_item.items():
                    logged[item_id] = logged.get(item_id, 0) + ms

        def ticket(item: Item, n: int) -> ZohoTicket:
            meta = self.meta.get(item.project_id, Meta())
            st = meta.statuses.get(item.status_id or "")
            mins = logged.get(item.id, 0) // 60_000
            project = self.projects.get(item.project_id)
            return ZohoTicket(
                id=item.id, key=f"#{item.number}", title=item.name,
                project=project.name if project else None,
                status_name=st[0] if st else None, type=meta.types.get(item.type_id or "") or None,
                sprint=meta.sprints.get(item.container_id) or (
                    "Backlog" if item.container_id in (meta.backlog, project.backlog_id if project else None) else None),
                priority=priority(meta.priorities.get(item.priority_id or "")),
                status="progress" if (st is not None and st[1] == 2) or (cur is not None and cur.item_id == item.id) else "todo",
                due=item.due, logged_min=mins, today_min=mins, color=COLORS[n % len(COLORS)])

        rank = {"high": 0, "medium": 1, "low": 2, None: 3}
        tickets = [ticket(i, n) for n, i in enumerate(self.items.values())]
        timer = None
        if cur is not None:
            tid = cur.item_id or f"timer-{cur.id}"
            if cur.item_id not in self.items:  # running on a ticket that isn't in my lists: show it anyway
                project = self.projects.get(cur.project_id or "")
                tickets.append(ZohoTicket(id=tid, key=f"#{cur.number or '?'}", title=cur.name or "A Zoho ticket",
                                          project=project.name if project else None, status="progress",
                                          today_min=logged.get(tid, 0) // 60_000,
                                          logged_min=logged.get(tid, 0) // 60_000))
            timer = ZohoTimer(ticket_id=tid, running=not cur.paused, elapsed_ms=cur.elapsed(now), at=now)
        tickets.sort(key=lambda t: (timer is None or t.id != timer.ticket_id, -t.today_min, rank[t.priority],
                                    -int(t.key[1:]) if t.key[1:].isdigit() else 0))
        shown = {t.id for t in tickets}
        return ZohoData(
            check_in=att.check_in if att else None,
            office_ms=att.worked_ms if att else None, office_at=att.at if att else None,
            office_in=att.is_in if att else True,
            break_min=att.break_ms // 60_000 if att else 0,
            target_min=round(self.cfg.target_hours * 60), shift_min=round(self.cfg.office_hours * 60),
            timer=timer, tickets=tickets, syncing=self.syncing, synced_at=self.synced_at,
            other_today_min=sum(ms for i, ms in logged.items() if i not in shown) // 60_000)

    def _publish(self) -> None:
        if self.hub is None:
            return
        data = self.snapshot()
        self.publish("zoho", data)
        if isinstance(data, ZohoData) and self.zoho_on and self.items:
            # kept for the next start: projects, their statuses, my tickets and the logs read so far
            # (a day's logs only count on that day), but not the timer
            keep = json.loads(json.dumps({
                "v": 2, "synced_at": self.synced_at,
                "projects": [asdict(p) for p in self.projects.values()],
                "meta": {pid: {"statuses": m.statuses, "priorities": m.priorities, "types": m.types,
                               "prefixes": m.prefixes,
                               "sprints": m.sprints, "backlog": m.backlog, "at": m.at}
                         for pid, m in self.meta.items()},
                "items": [asdict(i) for i in self.items.values()],
                "logs": {pid: [day, by_item] for pid, (day, by_item) in self.logs.items()}}))
            if keep != self._cached:
                self._cached = keep
                self.store.set(CACHE_KEY, keep)
