"""Zoho Sprints client (India data centre) for the `zoho` topic: my tickets, today's time logs
and the item timer.

The calls, parameters and response shapes follow the CSAP timer app's Zoho client, which was
tested against the real workspace. Two kinds of endpoints are used:

- documented ones (teams, projects, sprints, items, statuses, priorities, time logs);
- the timer endpoints Zoho's own web app uses (`/timer/`, `starttimer`, pause / resume / stop).
  Those are NOT in Zoho's public docs and can change without notice; every caller treats a
  failure there as "the timer isn't available", never as lost data.

Zoho answers lists as tables: `<x>_prop` maps a column name to its position and `<x>JObj` maps
an id to a row of values. Columns are always looked up by name.

Auth is a Zoho "Self Client" (api-console.zoho.in): client id + secret + a refresh token made
once by `deskpanel-agent zoho-login`. Tokens are never logged.
"""
from __future__ import annotations

import asyncio
import datetime as dt
import html
import json
import logging
import re
import time
from dataclasses import dataclass, field
from typing import Any, Awaitable, Callable
from urllib.parse import quote

import httpx

log = logging.getLogger(__name__)

ACCOUNTS = "https://accounts.zoho.in"
API = "https://sprintsapi.zoho.in/zsapi"
CONSOLE = "https://api-console.zoho.in"

# What the Self Client's grant code is made with. The first ten are what the CSAP timer app
# uses for the same calls; the last three let the agent find who you are in the workspace.
SCOPES = (
    "ZohoSprints.teams.READ",
    "ZohoSprints.projects.READ",
    "ZohoSprints.projectusers.READ",
    "ZohoSprints.sprints.READ",
    "ZohoSprints.items.READ",
    "ZohoSprints.items.UPDATE",
    "ZohoSprints.timesheets.READ",
    "ZohoSprints.timesheets.CREATE",
    "ZohoSprints.timesheets.UPDATE",
    "ZohoSprints.globalview.READ",
    "ZohoSprints.settings.READ",
    "zohoprofile.userinfo.read",
)

ID = re.compile(r"^[0-9]{1,20}$")
PAGE = 250          # rows per page (Zoho's maximum)
MAX_PAGES = 20
ALREADY_RUNNING = re.compile(r"already running timer", re.I)
UNDER_A_MINUTE = re.compile(r"less(?:er)? than a minute", re.I)

# OAuth `error` values that mean the Self Client or its refresh token is no longer valid.
_OAUTH_DEAD = {"invalid_code", "invalid_client", "invalid_client_secret", "invalid_grant", "invalid_token",
               "unauthorized_client", "access_denied"}


class ZohoError(Exception):
    """A call Zoho refused or that didn't get through.

    kind: auth | permission | not_found | throttle | validation | transient | malformed | network.
    `sent` is False only when the request certainly never reached Zoho."""

    def __init__(self, kind: str, message: str = "", *, code: str | None = None, retry_after: float | None = None):
        super().__init__(message or kind)
        self.kind = kind
        self.message = message
        self.code = code
        self.retry_after = retry_after

    @property
    def unclear(self) -> bool:
        """A write that failed this way may still have been applied: read before trying again."""
        return self.kind in ("transient", "malformed", "network")


# ------------------------------------------------------------------ encoding and decoding


def encode(params: dict[str, Any] | None) -> str:
    """Query string / form body as Zoho expects it: lists and objects as compact JSON, spaces as
    %20, None dropped."""
    out = []
    for k, v in (params or {}).items():
        if v is None:
            continue
        if isinstance(v, bool):
            s = "true" if v else "false"
        elif isinstance(v, (list, tuple, dict)):
            s = json.dumps(v, separators=(",", ":"))
        else:
            s = str(v)
        out.append(f"{quote(str(k), safe='')}={quote(s, safe='')}")
    return "&".join(out)


def zid(v: Any) -> str | None:
    """An id as a decimal string; None for anything else. Zoho's "none" ids (0, -1) are None too."""
    if isinstance(v, bool):
        return None
    if isinstance(v, int):
        v = str(v)
    if isinstance(v, str) and ID.match(v.strip()) and v.strip().strip("0"):
        return v.strip()
    return None


def to_ms(v: Any) -> int | None:
    """Epoch ms from a number, a numeric string or a date string; None for empty, 0 and -1."""
    if isinstance(v, bool) or v is None:
        return None
    if isinstance(v, (int, float)):
        return int(v) if v > 0 else None
    if isinstance(v, str):
        s = v.strip()
        if re.fullmatch(r"-?\d+(\.\d+)?", s):
            n = float(s)
            return int(n) if n > 0 else None
        try:
            t = dt.datetime.fromisoformat(s.replace("Z", "+00:00"))
        except ValueError:
            return None
        return int((t if t.tzinfo else t.astimezone()).timestamp() * 1000)
    return None


def truthy(v: Any) -> bool:
    return v is True or v == 1 or (isinstance(v, str) and v.strip().lower() in ("true", "1"))


def _pair(body: dict, hint: str) -> tuple[dict, Any] | None:
    """The `<hint>_prop` / `<hint>JObj` pair, or the only such pair in the body."""
    prop, rows = body.get(f"{hint}_prop"), body.get(f"{hint}JObj")
    if isinstance(prop, dict):
        return prop, rows
    pairs = [(body[k], body.get(k[:-5] + "JObj")) for k in body
             if k.endswith("_prop") and isinstance(body[k], dict) and (k[:-5] + "JObj") in body]
    return pairs[0] if len(pairs) == 1 else None


def table(body: Any, hint: str) -> list[dict[str, Any]]:
    """Rows of a Zoho table as dicts (column name → value), with the row's key as `__id`.
    A body without the table is an empty list."""
    if not isinstance(body, dict):
        return []
    pair = _pair(body, hint)
    if pair is None:
        return []
    prop, rows = pair
    cols: list[tuple[str, int]] = []
    for name, idx in prop.items():
        if isinstance(idx, int) and not isinstance(idx, bool) and idx >= 0:
            cols.append((name, idx))
        elif isinstance(idx, str) and idx.isdigit():
            cols.append((name, int(idx)))
    out = []
    if isinstance(rows, dict):
        for key, values in rows.items():
            if isinstance(values, list):
                row: dict[str, Any] = {"__id": key}
                for name, idx in cols:
                    row[name] = values[idx] if idx < len(values) else None
                out.append(row)
    return out


def pick(row: dict[str, Any], *names: str) -> Any:
    """The first of these columns the row has: exact name first, then ignoring case."""
    for n in names:
        if n in row:
            return row[n]
    lower = {k.lower(): v for k, v in row.items()}
    for n in names:
        if n.lower() in lower:
            return lower[n.lower()]
    return None


def has_more(body: dict) -> bool:
    return truthy(body.get("hasNext")) or truthy(body.get("next"))


def plain_text(v: Any, limit: int = 6000) -> str:
    """Zoho's rich-text description as plain text: line breaks kept, tags and entities gone."""
    if not isinstance(v, str):
        return ""
    s = re.sub(r"(?i)<\s*(br\s*/?|/div|/p|/li|/h[1-6]|/tr)\s*>", "\n", v)
    s = re.sub(r"(?i)<\s*li[^>]*>", "• ", s)
    s = html.unescape(re.sub(r"<[^>]+>", "", s)).replace("\xa0", " ")
    lines = [" ".join(l.split()) for l in s.splitlines()]
    s = re.sub(r"\n{3,}", "\n\n", "\n".join(lines)).strip()
    return s if len(s) <= limit else s[:limit].rstrip() + "…"


def log_date(v: Any) -> str | None:
    """A log's day as YYYY-MM-DD. Zoho sends the end of the business day in UTC
    ("2026-12-18T18:29:59.999Z" is 23:59 IST on the 18th), so a date string's first ten characters
    are the day; a bare timestamp is read in the laptop's timezone."""
    if isinstance(v, str) and re.match(r"\d{4}-\d{2}-\d{2}", v.strip()):
        return v.strip()[:10]
    ms = to_ms(v)
    return None if ms is None else dt.datetime.fromtimestamp(ms / 1000).date().isoformat()


def log_ms(v: Any) -> int:
    """A log's duration in ms: Zoho sends ms ("3600000"); "HH:MM" and "1h 30m" are accepted."""
    if isinstance(v, bool) or v is None:
        return 0
    if isinstance(v, (int, float)):
        return max(0, int(v))
    s = str(v).strip()
    if re.fullmatch(r"\d+(\.\d+)?", s):
        return int(float(s))
    if m := re.fullmatch(r"(\d+):(\d{1,2})", s):
        return (int(m[1]) * 60 + int(m[2])) * 60_000
    if m := re.fullmatch(r"(?:(\d+)\s*h)?\s*(?:(\d+)\s*m)?", s, re.I):
        return (int(m[1] or 0) * 60 + int(m[2] or 0)) * 60_000
    return 0


# ------------------------------------------------------------------ what the calls return


@dataclass
class Project:
    id: str
    name: str
    backlog_id: str | None = None
    board_id: str | None = None
    prefix: str | None = None
    number: str | None = None  # the 38 of "P38" in the website's addresses


@dataclass
class Member:
    id: str            # the Sprints user id
    name: str
    email: str | None = None
    zuid: str | None = None


@dataclass
class Item:
    id: str
    project_id: str
    container_id: str  # the sprint or backlog it is in (needed to change it)
    number: str
    name: str
    status_id: str | None = None
    priority_id: str | None = None
    type_id: str | None = None
    owners: tuple[str, ...] = ()
    due: str | None = None  # local date, if the listing carries one


@dataclass
class Log:
    id: str
    item_id: str | None
    owner: str | None
    date: str | None
    ms: int


@dataclass
class Timer:
    id: str
    item_id: str | None = None
    project_id: str | None = None
    owner: str | None = None
    name: str | None = None
    number: str | None = None
    prefix: str | None = None       # the project's, e.g. "CW-"
    start_ms: int | None = None
    paused_ms: int = 0              # total time spent paused so far
    paused: bool = False
    paused_on: int | None = None

    def elapsed(self, now_ms: int) -> int:
        """Time on the timer: since the start, without the paused time; standing still while paused."""
        if self.start_ms is None:
            return 0
        until = (self.paused_on or now_ms) if self.paused else now_ms
        return max(0, until - self.start_ms - self.paused_ms)


_TIMER_ID = ("timerId", "timerid", "itemClockId")


def _timer(row: dict[str, Any], paused_details: dict, project_id: str | None) -> Timer | None:
    tid = zid(pick(row, *_TIMER_ID)) or zid(row.get("__id"))
    if tid is None:
        return None
    detail = paused_details.get(tid) if isinstance(paused_details.get(tid), dict) else {}
    paused = truthy(pick(row, "ispaused", "isPaused"))
    total = to_ms(pick(row, "totalpausedtime", "totalPausedTime")) or to_ms(pick(detail, "totalPausedTime")) or 0
    number = pick(row, "itemNumber", "itemNo")
    return Timer(
        id=tid,
        item_id=zid(pick(row, "itemId", "itemid", "timerItemId", "entityId")),
        project_id=zid(pick(row, "projectId", "projId")) or project_id,
        owner=zid(pick(row, "createdby", "createdBy", "userId", "ownerId", "zsUserId")),
        name=pick(row, "itemName", "name") if isinstance(pick(row, "itemName", "name"), str) else None,
        number=None if number is None else str(number),
        prefix=pick(row, "projPrefix") if isinstance(pick(row, "projPrefix"), str) else None,
        start_ms=to_ms(pick(row, "starttime", "startTime", "start_time")),
        paused_ms=total,
        paused=paused,
        paused_on=(to_ms(pick(row, "pausedon", "pausedOn")) or to_ms(pick(detail, "pausedOn"))) if paused else None,
    )


def _timer_rows(v: Any, depth: int = 0) -> list[dict] | None:
    """The readable timer list inside a body: a list of objects that carry a timer id."""
    if isinstance(v, list):
        rows = [x for x in v if isinstance(x, dict) and any(k in x for k in _TIMER_ID)]
        return rows if rows else None
    if isinstance(v, dict) and depth < 3:
        for x in v.values():
            if (rows := _timer_rows(x, depth + 1)) is not None:
                return rows
    return None


def decode_timers(body: Any, project_id: str | None = None) -> list[Timer]:
    """Timers from either shape Zoho sends: the `timer_prop` table (item timers, and the answers
    to start / pause) or a readable list of objects. No table and no list = no timers."""
    if not isinstance(body, dict):
        return []
    details = body.get("pausedDetails") if isinstance(body.get("pausedDetails"), dict) else {}
    # The timer table when it's there; else the readable rows. Other tables ride along in the
    # same answer (`integ_prop`), so "has some table" doesn't mean "has the timer table".
    if isinstance(body.get("timer_prop"), dict):
        rows = table(body, "timer")
    else:
        rows = _timer_rows(body) or table(body, "timer")
    return [t for r in rows if (t := _timer(r, details, project_id)) is not None]


def started_timer_id(body: Any) -> str | None:
    """The new timer's id from a `starttimer` answer."""
    if not isinstance(body, dict):
        return None
    ids = body.get("timerIds")
    if isinstance(ids, str):
        try:
            ids = json.loads(ids)
        except ValueError:
            ids = [ids]
    for v in ids if isinstance(ids, list) else [ids]:
        if (t := zid(v)) is not None:
            return t
    return zid(pick(body, *_TIMER_ID))


# ------------------------------------------------------------------ the client


def _classify(status: int, body: Any) -> ZohoError:
    code = None
    msg = ""
    if isinstance(body, dict):
        raw = body.get("code", body.get("errorCode"))
        code = None if raw is None else str(raw)
        msg = body.get("message") if isinstance(body.get("message"), str) else ""
        if code is None and isinstance(body.get("error"), str) and body["error"].lower() == "invalid_oauthtoken":
            code = "7601"
    by_code = {"7700": "auth", "7601": "auth", "7401": "permission", "7404": "not_found", "7421": "throttle",
               "7600": "validation", "7602": "validation", "7500": "transient"}
    kind = by_code.get(code or "")
    if kind is None:
        kind = ("auth" if status == 401 else "permission" if status == 403 else "not_found" if status == 404
                else "throttle" if status == 429 else "validation" if status in (400, 405, 409, 422)
                else "transient" if status >= 500 else "malformed")
    return ZohoError(kind, msg, code=code)


class Sprints:
    """One signed-in user's Zoho Sprints. Background reads are spaced out: Zoho allows 30 calls a
    minute, shared with the CSAP timer app on the phone, so this takes at most 18 of them (the
    first ten at once). `user=True` calls go at once."""

    def __init__(self, http: httpx.AsyncClient, client_id: str, client_secret: str, refresh_token: str, *,
                 per_minute: float = 18, burst: int = 10,
                 sleep: Callable[[float], Awaitable[None]] = asyncio.sleep,
                 clock: Callable[[], float] = time.monotonic):
        self.http = http
        self.client_id, self.client_secret, self.refresh_token = client_id, client_secret, refresh_token
        self._access: str | None = None
        self._access_until = 0.0
        self._token_lock = asyncio.Lock()
        self._sleep, self._clock = sleep, clock
        self._refill, self._burst = per_minute / 60, burst
        self._tokens, self._tokens_at = float(burst), clock()
        self._hold_until = 0.0
        self.calls = 0

    # -- token

    async def access_token(self, force: bool = False) -> str:
        async with self._token_lock:
            if force or self._access is None or self._clock() >= self._access_until - 60:
                body = await token_request(self.http, {
                    "grant_type": "refresh_token", "client_id": self.client_id,
                    "refresh_token": self.refresh_token, "client_secret": self.client_secret})
                self._access = body["access_token"]
                self._access_until = self._clock() + expires_in(body)
            return self._access

    # -- pacing

    async def _pace(self, user: bool) -> None:
        now = self._clock()
        self._tokens = min(self._burst, self._tokens + (now - self._tokens_at) * self._refill)
        self._tokens_at = now
        if not user:
            wait = max(0.0, self._hold_until - now, (1 - self._tokens) / self._refill if self._tokens < 1 else 0)
            if wait > 0:
                await self._sleep(wait)
                self._tokens = min(self._burst, self._tokens + wait * self._refill)
                self._tokens_at = self._clock()
        self._tokens -= 1

    # -- one call

    async def call(self, method: str, path: str, params: dict | None = None, form: dict | None = None, *,
                   user: bool = False, headers: dict | None = None) -> dict:
        """One API call; returns the body of a success. A refused token is refreshed once."""
        last: ZohoError | None = None
        for attempt in range(2):
            await self._pace(user)
            token = await self.access_token(force=attempt > 0)
            url = f"{API}{path}" + (f"?{encode(params)}" if params else "")
            h = {"Authorization": f"Zoho-oauthtoken {token}", **(headers or {})}
            content = None
            if method != "GET":
                h["Content-Type"] = "application/x-www-form-urlencoded"
                content = encode(form).encode()
            self.calls += 1
            try:
                r = await self.http.request(method, url, headers=h, content=content, timeout=15)
            except httpx.HTTPError as e:
                raise ZohoError("network", f"Couldn't reach Zoho ({type(e).__name__})") from None
            try:
                body = r.json()
            except ValueError:
                body = None
            if (r.is_success and isinstance(body, dict)
                    and str(body.get("status", "")).lower() == "success"):
                return body
            last = _classify(r.status_code, body)
            if last.kind == "throttle":
                retry = r.headers.get("retry-after", "")
                last.retry_after = float(retry) if retry.isdigit() else 60.0
                self._hold_until = self._clock() + last.retry_after
            if last.kind != "auth":
                break
        assert last is not None
        raise last

    async def pages(self, path: str, params: dict, max_pages: int = MAX_PAGES) -> list[dict]:
        """Every page of a list call (index is 1-based)."""
        out, index = [], 1
        for _ in range(max_pages):
            body = await self.call("GET", path, {**params, "index": index, "range": PAGE})
            out.append(body)
            if not has_more(body):
                break
            nxt = body.get("nextIndex", body.get("next_index"))
            index = int(nxt) if isinstance(nxt, (int, str)) and str(nxt).isdigit() and int(nxt) > index else index + PAGE
        return out

    # -- who and where

    async def user_info(self) -> Member | None:
        """The signed-in Zoho account (needs zohoprofile.userinfo.read); None if Zoho won't say."""
        try:
            r = await self.http.get(f"{ACCOUNTS}/oauth/user/info", timeout=15, headers={
                "Authorization": f"Zoho-oauthtoken {await self.access_token()}", "Accept": "application/json"})
            o = r.json()
        except (httpx.HTTPError, ValueError):
            return None
        if not r.is_success or not isinstance(o, dict) or isinstance(o.get("error"), str):
            return None
        zuid = zid(o.get("ZUID")) or zid(o.get("zuid")) or zid(o.get("user_id"))
        name = o.get("Display_Name") or o.get("display_name") or ""
        return Member(id="", name=str(name), email=o.get("Email") or o.get("email"), zuid=zuid)

    async def teams(self) -> tuple[list[tuple[str, str]], str | None]:
        body = await self.call("GET", "/teams/")
        out = []
        for p in body.get("portals") or []:
            if isinstance(p, dict) and (t := zid(p.get("zsoid"))):
                out.append((t, str(p.get("orgName") or p.get("teamName") or p.get("name") or t)))
        return out, zid(body.get("myTeamId"))

    async def site(self, team: str) -> tuple[str, str] | None:
        """Where the workspace lives on the web: (base address, its name in addresses), e.g.
        ("https://sprints.zoho.in", "codesap")."""
        body = await self.call("GET", "/teams/", user=True)
        for p in body.get("portals") or []:
            if isinstance(p, dict) and zid(p.get("zsoid")) == team and isinstance(body.get("baseURL"), str):
                name = p.get("teamName") or p.get("orgName")
                return (body["baseURL"].rstrip("/"), str(name)) if name else None
        return None

    async def projects(self, team: str) -> list[Project]:
        out: dict[str, Project] = {}
        for body in await self.pages(f"/team/{team}/projects/", {"action": "data"}):
            prefixes = body.get("prefixObj") if isinstance(body.get("prefixObj"), dict) else {}
            for row in table(body, "project"):
                pid = zid(row["__id"])
                if pid is None:
                    continue
                prefix = prefixes.get(pid, pick(row, "prefixObj", "prefix"))
                if isinstance(prefix, dict):
                    prefix = prefix.get("prefix")
                out[pid] = Project(
                    id=pid, name=str(pick(row, "projName", "projectName", "name") or pid),
                    backlog_id=zid(pick(row, "backlogId")), board_id=zid(pick(row, "kanbanBoardId")),
                    prefix=prefix if isinstance(prefix, str) and prefix else None,
                    number=str(pick(row, "projNo")) if str(pick(row, "projNo") or "").isdigit() else None)
        return list(out.values())

    async def members(self, team: str, project: str) -> list[Member]:
        out: dict[str, Member] = {}
        zuids: dict[str, str] = {}
        for body in await self.pages(f"/team/{team}/projects/{project}/users/", {"action": "data", "type": 1}):
            m = next((v for k, v in body.items() if k.lower() == "zsuseridvszuid" and isinstance(v, dict)), {})
            zuids.update({str(k): str(v) for k, v in m.items()})
            for row in table(body, "user"):
                if (uid := zid(row["__id"])) is not None:
                    out[uid] = Member(id=uid, name=str(pick(row, "displayName") or uid),
                                      email=pick(row, "emailId", "email"), zuid=zid(pick(row, "iamUserId")))
        for uid, m in out.items():
            m.zuid = m.zuid or zid(zuids.get(uid))
        return list(out.values())

    # -- tickets

    async def backlog_id(self, team: str, project: str) -> str | None:
        """The project's backlog: the container its unscheduled items are in. (The project list
        doesn't carry it; this call does.)"""
        body = await self.call("GET", f"/team/{team}/projects/{project}/", {"action": "getbacklog"})
        return zid(body.get("backlogId"))

    async def sprints(self, team: str, project: str) -> dict[str, str]:
        """Upcoming and active sprints, id → name (the backlog is separate: `backlog_id`)."""
        out: dict[str, str] = {}
        for body in await self.pages(f"/team/{team}/projects/{project}/sprints/", {"action": "data", "type": [1, 2]}):
            out.update({s: str(pick(row, "sprintName", "name") or "") for row in table(body, "sprint")
                        if (s := zid(row["__id"])) is not None})
        return out

    async def statuses(self, team: str, project: str) -> dict[str, tuple[str, int, int]]:
        """Status id → (name, type, order). Type 0 = open, 1 = closed, 2 = in progress."""
        out: dict[str, tuple[str, int, int]] = {}
        for body in await self.pages(f"/team/{team}/projects/{project}/itemstatus/", {"action": "data"}):
            for row in table(body, "status"):
                sid, kind = zid(row["__id"]), pick(row, "statusType")
                if sid is None or str(kind) not in ("0", "1", "2"):
                    continue
                # the workflow's order is the top-level `statusIds` list
                ids = [zid(v) for v in body.get("statusIds") or []] if isinstance(body.get("statusIds"), list) else []
                order = pick(row, "sortOrder", "sequence", "order")
                out[sid] = (str(pick(row, "statusName", "name") or "").strip(), int(kind),
                            ids.index(sid) if sid in ids else int(order) if str(order).isdigit() else len(out))
        return out

    async def item_types(self, team: str, project: str) -> tuple[dict[str, str], dict[str, str]]:
        """Item type id → name (Story, Task, Bug…), and id → the letter before a ticket's number
        in the website's addresses (the I of "I521")."""
        body = await self.call("GET", f"/team/{team}/projects/{project}/itemtype/", {"action": "data"})
        rows = [(t, row) for row in table(body, "projItemType") if (t := zid(row["__id"])) is not None]
        return ({t: str(pick(row, "itemTypeName", "name") or "") for t, row in rows},
                {t: str(pick(row, "prefix") or "") for t, row in rows})

    async def priorities(self, team: str, project: str) -> dict[str, str]:
        body = await self.call("GET", f"/team/{team}/projects/{project}/priority/", {"action": "data"})
        return {p: str(pick(row, "priorityName", "name") or "") for row in table(body, "priority")
                if (p := zid(row["__id"])) is not None}

    async def items(self, team: str, project: str, container: str, owner: str | None) -> list[Item]:
        """Items in one sprint or backlog, sub-items included; only [owner]'s when given."""
        params: dict[str, Any] = {"action": "data", "subitem": True}
        if owner:
            params["filter"] = {"queryType": 1, "jsontmpl": "item_default", "I-owner": [owner]}
        out = []
        for body in await self.pages(f"/team/{team}/projects/{project}/sprints/{container}/item/", params):
            for row in table(body, "item"):
                iid = zid(row["__id"])
                if iid is None:
                    continue
                owners = pick(row, "ownerId")
                if isinstance(owners, str) and owners.strip().startswith("["):
                    try:
                        owners = json.loads(owners)
                    except ValueError:
                        owners = []
                owners = owners if isinstance(owners, list) else [owners]
                due = to_ms(pick(row, "endDate", "itemEndDate", "dueDate"))
                out.append(Item(
                    id=iid, project_id=project, container_id=zid(pick(row, "sprintId")) or container,
                    number=str(pick(row, "itemNo") or "").strip(),
                    name=" ".join(str(pick(row, "itemName", "name") or "").split()),  # Zoho keeps stray spaces
                    status_id=zid(pick(row, "statusId")), priority_id=zid(pick(row, "projPriorityId")),
                    type_id=zid(pick(row, "projItemTypeId")),
                    owners=tuple(o for v in owners if (o := zid(v)) is not None),
                    due=None if due is None else dt.datetime.fromtimestamp(due / 1000).date().isoformat()))
        return out

    async def item_details(self, team: str, item: Item) -> dict[str, Any]:
        """One item in full: its description as plain text, who made it and who has it, dates."""
        body = await self.call(
            "GET", f"/team/{team}/projects/{item.project_id}/sprints/{item.container_id}/item/{item.id}/",
            {"action": "details"}, user=True)
        row = next((r for r in table(body, "item") if zid(r["__id"]) == item.id), None) or {}
        names = body.get("userDisplayName") if isinstance(body.get("userDisplayName"), dict) else {}
        owners = pick(row, "ownerId")
        owners = owners if isinstance(owners, list) else [owners]

        def day(v: Any) -> str | None:
            ms = to_ms(v)
            return None if ms is None else dt.datetime.fromtimestamp(ms / 1000).date().isoformat()

        points = pick(row, "points", "storyPoints")
        return {
            "description": plain_text(pick(row, "description", "itemDescription")),
            "created_at": to_ms(pick(row, "createdTime")),
            "created_by": names.get(str(pick(row, "createdBy"))),
            "owners": [str(names[str(o)]) for o in owners if str(o) in names],
            "start": day(pick(row, "startDate", "itemStartDate")),
            "due": day(pick(row, "endDate", "itemEndDate")),
            "points": points if isinstance(points, (int, float)) and not isinstance(points, bool) and points > 0 else None,
            "status_id": zid(pick(row, "statusId")),
        }

    async def set_status(self, team: str, item: Item, status_id: str) -> None:
        # never an `action` here: on this URL `action=clone` copies the item
        await self.call("POST", f"/team/{team}/projects/{item.project_id}/sprints/{item.container_id}/item/{item.id}/",
                        form={"statusid": status_id}, user=True)

    # -- time logs

    async def logs(self, team: str, project: str, since: str, max_pages: int = 4) -> list[Log]:
        """The project's time logs from [since] (YYYY-MM-DD) on. They come newest first, so reading
        stops at the first page that reaches back past that day."""
        out, index = [], 1
        for _ in range(max_pages):
            body = await self.call("GET", f"/team/{team}/projects/{project}/timesheet/", {
                "action": "data", "listviewtype": 0, "logtypes": [0], "index": index, "range": PAGE})
            rows = table(body, "log")
            for row in rows:
                owner = pick(row, "Owner", "ownerId", "owner")
                out.append(Log(
                    id=zid(pick(row, "tLogId")) or str(row["__id"]),
                    item_id=zid(pick(row, "itemId")) or zid(pick(row, "logEntityId")),
                    owner=zid(owner[0] if isinstance(owner, list) and owner else owner),
                    date=log_date(pick(row, "logDate")), ms=log_ms(pick(row, "logTime"))))
            dates = [d for d in (log_date(pick(r, "logDate")) for r in rows) if d]
            if not has_more(body) or not rows or (dates and min(dates) < since):
                break
            index += PAGE
        return [l for l in out if l.date is not None and l.date >= since]

    # -- the timer (undocumented endpoints: see the module docstring)

    async def my_timers(self, team: str, user_id: str, paused: bool) -> list[Timer]:
        """My running (or paused) timers across every project. Each row carries the timer, its
        item, project and sprint, the start time and whether it's paused."""
        body = await self.call(
            "GET", f"/team/{team}/timer/",
            {"action": "timer", "timerType": 1 if paused else 0, "initialFetch": False, "index": 1, "range": 50,
             "userid": user_id})
        return decode_timers(body)

    async def item_timers(self, team: str, project: str, item_ids: list[str], *, user: bool = False) -> list[Timer]:
        """Timers on these items of one project (anyone's: check the owner)."""
        body = await self.call("GET", f"/team/{team}/projects/{project}/timer/",
                               {"action": "itemtimer", "itemIdArr": item_ids}, user=user)
        return decode_timers(body, project)

    async def start_timer(self, team: str, project: str, item: str, now_ms: int) -> str | None:
        """Starts a timer on the item; its id, or None when Zoho said yes without one."""
        body = await self.call("POST", f"/team/{team}/projects/{project}/item/{item}/starttimer/",
                               form={"forcestart": False, "time": now_ms}, user=True)
        return started_timer_id(body)

    async def timer_action(self, team: str, project: str, item: str, timer: str, action: str, now_ms: int) -> dict:
        """pause | resume | stop. Stopping makes Zoho write the time log itself (a timer under a
        minute is dropped: the answer's `message` says so)."""
        assert action in ("pause", "resume", "stop")
        form: dict[str, Any] = {"action": action, "time": now_ms}
        if action == "resume":
            form["forcestart"] = False
        if action == "stop":
            form["forcestop"] = False
        return await self.call("POST", f"/team/{team}/projects/{project}/item/{item}/timer/{timer}/",
                               form=form, user=True)


# ------------------------------------------------------------------ the token endpoint


def expires_in(body: dict) -> float:
    """Seconds an access token lasts (Zoho has sent seconds, and ms with `expires_in_sec`)."""
    sec = body.get("expires_in_sec")
    if isinstance(sec, (int, float)) and sec > 0:
        return float(sec)
    raw = body.get("expires_in")
    if isinstance(raw, (int, float)) and raw > 0:
        return raw / 1000 if raw > 86_400 else float(raw)
    return 3600.0


async def token_request(http: httpx.AsyncClient, form: dict[str, str]) -> dict:
    """POST accounts.zoho.in/oauth/v2/token. Returns the body (with `access_token`); raises
    ZohoError `auth` when the client, code or refresh token is no longer valid."""
    try:
        r = await http.post(f"{ACCOUNTS}/oauth/v2/token", data=form, timeout=20,
                            headers={"Accept": "application/json"})
    except httpx.HTTPError as e:
        raise ZohoError("network", f"Couldn't reach Zoho ({type(e).__name__})") from None
    try:
        body = r.json()
    except ValueError:
        body = None
    if not isinstance(body, dict):
        raise ZohoError("transient" if r.status_code >= 500 else "malformed", "Zoho sent an unexpected sign-in answer")
    err = body.get("error")
    if isinstance(err, str) and err:
        code = re.sub(r"[^a-z_]", "", err.lower())[:64]
        if r.status_code == 429 or re.search("too many requests", str(body.get("error_description", "")), re.I):
            raise ZohoError("throttle", "Zoho is limiting sign-in requests. Try again in a few minutes.", code=code)
        raise ZohoError("auth" if code in _OAUTH_DEAD else "validation", f"Zoho refused the sign-in ({code})", code=code)
    if not r.is_success or not isinstance(body.get("access_token"), str) or not body["access_token"]:
        raise ZohoError("transient" if r.status_code >= 500 else "malformed", "Zoho sent an unexpected sign-in answer")
    return body


@dataclass
class Identity:
    team_id: str | None = None
    team_name: str | None = None
    user: Member | None = None                         # me in the workspace, once known
    candidates: list[Member] = field(default_factory=list)  # to pick from when Zoho won't say who I am


async def find_identity(api: Sprints, team_id: str | None = None) -> Identity:
    """The workspace and the signed-in user's Sprints id: the Zoho account's id is matched to the
    member lists of up to three projects."""
    teams, mine = await api.teams()
    chosen = next((t for t in teams if t[0] == team_id), None) or next((t for t in teams if t[0] == mine), None) \
        or (teams[0] if len(teams) == 1 else None)
    if chosen is None:
        return Identity()
    out = Identity(team_id=chosen[0], team_name=chosen[1])
    me = await api.user_info()
    seen: dict[str, Member] = {}
    for p in (await api.projects(chosen[0]))[:3]:
        try:
            members = await api.members(chosen[0], p.id)
        except ZohoError:
            continue
        for m in members:
            seen.setdefault(m.id, m)
            same_mail = me and me.email and m.email and me.email.lower() == m.email.lower()
            if me and ((me.zuid and m.zuid == me.zuid) or same_mail):
                m.zuid = m.zuid or me.zuid
                out.user = m
                return out
    out.candidates = sorted(seen.values(), key=lambda m: m.name.lower())
    return out
