"""Zoho Sprints: the client's encoding / decoding, and the collector against a pretend Zoho."""
import asyncio
import datetime as dt
import json
from urllib.parse import parse_qs, urlsplit

import httpx
import pytest

from deskpanel_agent.collectors import zoho as zc
from deskpanel_agent.collectors.zoho import ZohoCollector
from deskpanel_agent.config import CsapCfg, ZohoCfg
from deskpanel_agent.hub import ActionError, Hub
from deskpanel_agent.storage import Store
from deskpanel_agent.zoho_sprints import (
    Sprints, Timer, ZohoError, decode_timers, encode, find_identity, log_date, log_ms, started_timer_id, table,
)

T, ME, MATE, ZUID = "60029704084", "5001", "5002", "95001"
NOW = int(dt.datetime(2026, 12, 18, 14, 35).timestamp() * 1000)
TODAY, YESTERDAY = "2026-12-18", "2026-12-17"


async def _noop(_d):
    pass


# ------------------------------------------------------------------ pure pieces


def test_encode_matches_zoho():
    assert encode({"action": "itemtimer", "itemIdArr": ["7001", "7002"]}) == \
        "action=itemtimer&itemIdArr=%5B%227001%22%2C%227002%22%5D"
    assert encode({"type": [1, 2], "subitem": True, "x": None, "name": "a b"}) == "type=%5B1%2C2%5D&subitem=true&name=a%20b"
    assert parse_qs(encode({"filter": {"queryType": 1, "jsontmpl": "item_default", "I-owner": ["5001"]}}))["filter"] == \
        ['{"queryType":1,"jsontmpl":"item_default","I-owner":["5001"]}']


def test_table_reads_columns_by_name():
    body = {"status": "success", "item_prop": {"itemName": 0, "itemNo": "1"},
            "itemJObj": {"7001": ["Item", "7"], "7002": "broken"}}
    assert table(body, "item") == [{"__id": "7001", "itemName": "Item", "itemNo": "7"}]
    # another name for the pair, an empty table, no table at all
    assert table({"x_prop": {"a": 0}, "xJObj": {"1": ["v"]}}, "project") == [{"__id": "1", "a": "v"}]
    assert table({"item_prop": {"a": 0}, "itemJObj": {}}, "item") == []
    assert table({"hasAddPerm": True, "status": "success"}, "timer") == []


def test_log_dates_and_durations():
    assert log_date("2026-12-18T18:29:59.999Z") == "2026-12-18"  # the end of the 18th in India
    assert log_date(str(NOW)) == TODAY
    assert log_date("") is None
    assert [log_ms(v) for v in ("3600000", 1020000, "01:07", "1h 30m", "45m", "junk", None)] == \
        [3600000, 1020000, 67 * 60000, 90 * 60000, 45 * 60000, 0, 0]


# the item-timer answer as Zoho really sends it (a paused timer)
LIVE_TIMER = {
    "timerJObj": {"29350000001770031": ["29350000001770031", "1792089667233", "29350000001740109", True,
                                        "29350000001131047", "29350000001740109"]},
    "timerIds": ["29350000001770031"],
    "pausedDetails": {"29350000001770031": {"totalPausedTime": "0", "pausedOn": "1792089693382"}},
    "userDisplayName": {}, "timer_prop": {"start_time": 1, "timerItemId": 5, "itemClockId": 0, "ispaused": 3, "ownerId": 4},
    "hasAddPerm": True, "zsuserIdvsZUID": {}, "status": "success"}


def test_decodes_the_item_timer_table():
    (t,) = decode_timers(LIVE_TIMER, "11")
    assert (t.id, t.item_id, t.project_id, t.owner) == ("29350000001770031", "29350000001740109", "11", "29350000001131047")
    assert t.paused and t.paused_on == 1792089693382 and t.start_ms == 1792089667233
    assert t.elapsed(1792089693382 + 999_999) == 1792089693382 - 1792089667233  # stands still while paused
    assert started_timer_id(LIVE_TIMER) == "29350000001770031"
    assert decode_timers({"hasAddPerm": True, "status": "success"}) == []


def test_decodes_the_readable_timer_list_and_counts_time():
    body = {"status": "success", "RunningTimerCount": 1, "timers": [
        {"timerId": "880001", "createdby": "5001", "itemName": "Login page", "projPrefix": "CW-", "itemTypePrefix": "I",
         "itemNumber": 1256, "starttime": "1792040400000", "totalpausedtime": "600000", "ispaused": False, "pausedon": "-1"}]}
    (t,) = decode_timers(body)
    assert (t.id, t.owner, t.number, t.prefix, t.item_id) == ("880001", "5001", "1256", "CW-", None)
    assert not t.paused and t.paused_on is None
    assert t.elapsed(1792040400000 + 3_600_000) == 3_000_000  # an hour since the start, ten minutes paused
    assert decode_timers({"status": "success", "timers": []}) == []
    assert Timer(id="1").elapsed(NOW) == 0


# "My timers" as Zoho really answers it (ids shortened): other tables ride along in the same body.
_MY_TIMER_EXTRAS = {"next": "False", "ItemIntegObj": {"7001": ["0", "x"]}, "integ_prop": {"integlist": "1", "itemaddedvia": "0"},
                    "userDisplayName": {"5001": "rahul pt"}, "typeIdVsName": {"6485": "Task"}, "nextIndex": "51",
                    "Admin": "False", "pausedDetails": {"880001": {"totalPausedTime": "2695"}}, "status": "success"}
_MY_TIMER_ROW = {"itemTypeImage": "1", "prefix": "I", "itemNo": "654", "ispaused": False, "ownerId": "5001", "addedVia": 0,
                 "baseType": 0, "start_time": "1797575285762", "itemId": "7001", "sprintId": "110",
                 "itemName": "[Admin]Last added should be show first in the list", "sprintType": 2, "timerItemId": "7001",
                 "itemClockId": "880001", "projectId": "11"}


def test_decodes_my_timers_in_both_real_shapes():
    cols = list(_MY_TIMER_ROW)
    native = {**_MY_TIMER_EXTRAS, "timerIds": ["880001"], "timer_prop": {c: str(i) for i, c in enumerate(cols)},
              "timerJObj": {"880001": [_MY_TIMER_ROW[c] for c in cols]}}
    readable = {**_MY_TIMER_EXTRAS, "timers": [{**_MY_TIMER_ROW, "timerId": "880001"}]}
    for body in (native, readable):
        (t,) = decode_timers(body)
        assert (t.id, t.item_id, t.project_id, t.owner, t.number) == ("880001", "7001", "11", "5001", "654")
        assert not t.paused and t.start_ms == 1797575285762 and t.paused_ms == 2695
        assert t.elapsed(1797575285762 + 600_000) == 600_000 - 2695
    # none running: Zoho sends no table and no list
    assert decode_timers({"Admin": "False", "status": "success"}) == []


# ------------------------------------------------------------------ a pretend Zoho


def _tbl(name: str, cols: list[str], rows: dict[str, list]) -> dict:
    return {"status": "success", f"{name}_prop": {c: i for i, c in enumerate(cols)}, f"{name}JObj": rows, "hasNext": False}


class Zoho:
    """Answers the calls the collector makes, and keeps one user's timers."""

    def __init__(self):
        self.calls: list[tuple[str, str, dict]] = []
        self.timers: dict[str, dict] = {}   # timer id → readable row (+ item, project)
        self.next_id = 880001
        self.expired = False                # the next API call is told the token is no longer good
        self.timer_list = True              # False = the "my timers" list is website-only
        self.refuse_start: str | None = None
        self.stop_message = "Timer stopped"
        self.tokens = 0
        self.statuses: dict[str, str] = {"7001": "101", "7002": "100", "7003": "102", "7004": "103", "7005": "100"}
        self.due: dict[str, int] = {}
        self.new_logs: dict[str, list] = {}  # logs Zoho wrote after a timer stop
        self.base_url = "https://sprints.zoho.in"

    def transport(self) -> httpx.MockTransport:
        return httpx.MockTransport(self.handle)

    def add_timer(self, item: str, number: int, *, owner=ME, started=NOW - 2_537_000, paused_on=None, total=0) -> str:
        tid = str(self.next_id)
        self.next_id += 1
        self.timers[tid] = {"timerId": tid, "createdby": owner, "itemName": "x", "projPrefix": "SF-", "itemTypePrefix": "I",
                            "itemNumber": number, "starttime": str(started), "totalpausedtime": str(total),
                            "ispaused": paused_on is not None, "pausedon": str(paused_on or -1), "_item": item}
        return tid

    def handle(self, req: httpx.Request) -> httpx.Response:
        url = urlsplit(str(req.url))
        q = {k: v[0] for k, v in parse_qs(url.query).items()}
        form = {k: v[0] for k, v in parse_qs(req.content.decode()).items()}
        path = url.path
        if url.netloc == "accounts.zoho.in":
            if path == "/oauth/user/info":
                return httpx.Response(200, json={"ZUID": int(ZUID), "Display_Name": "rahul pt", "Email": "me@example.com"})
            self.tokens += 1
            if form.get("refresh_token") == "dead":
                return httpx.Response(200, json={"error": "invalid_code"})
            extra = {"refresh_token": "rt-new"} if form.get("grant_type") == "authorization_code" else {}
            return httpx.Response(200, json={"access_token": f"A{self.tokens}", "expires_in": 3600, **extra})
        assert req.headers["authorization"].startswith("Zoho-oauthtoken A")
        path = path.removeprefix("/zsapi")
        self.calls.append((req.method, path, {**q, **form}))
        if self.expired:
            self.expired = False
            return httpx.Response(400, json={"status": "failed", "code": 7601, "message": "Invalid oauthToken"})
        return httpx.Response(200, json=self.answer(req.method, path, q, form))

    def answer(self, method: str, path: str, q: dict, form: dict) -> dict:
        p = f"/team/{T}"
        if path == "/teams/":
            return {"status": "success", "portals": [{"zsoid": T, "orgName": "codesap", "teamName": "codesap"}],
                    "myTeamId": "-1", "baseURL": self.base_url}
        if path == f"{p}/projects/":  # like the real list: no backlog id in it
            return {**_tbl("project", ["projName", "projNo"], {"11": ["Storefront", "38"], "12": ["Admin panel", "42"]}),
                    "prefixObj": {"11": "SF", "12": "AP"}}
        if q.get("action") == "getbacklog":
            return {"status": "success", "backlogId": {"11": "119", "12": "129"}[path.rstrip("/").split("/")[-1]]}
        if path.endswith("/users/"):
            return {**_tbl("user", ["displayName", "emailId", "iamUserId"],
                           {ME: ["rahul pt", "me@example.com", ZUID], MATE: ["Jacob Tom", "j@example.com", "95002"]}),
                    "zsuserIdvsZUID": {ME: ZUID}}
        if path.endswith("/itemstatus/"):  # the rows come in no particular order; `statusIds` is the workflow's
            return {**_tbl("status", ["statusName", "statusType"],
                           {"101": ["In progress", 2], "100": ["To do", 0], "103": ["QA Review", 2], "102": ["Done", 1]}),
                    "statusIds": ["100", "103", "101", "102"]}
        if path.endswith("/priority/"):
            return _tbl("projPriority", ["priorityName"], {"400": ["High"], "401": ["Low"], "402": ["None"]})
        if path.endswith("/itemtype/"):
            return _tbl("projItemType", ["itemTypeName", "prefix"], {"300": ["Bug", "I"], "301": ["Task", "I"]})
        if "/sprints/" in path and "/item/" in path and q.get("action") == "details":
            item = path.rstrip("/").split("/")[-1]
            return {**_tbl("item", ["itemName", "itemNo", "statusId", "description", "createdTime", "createdBy", "ownerId",
                                    "endDate", "startDate", "points"],
                           {item: ["x", "1", self.statuses[item],
                                   "<div>Steps to reproduce<br/>1. Open the cart &amp; pay</div><ul><li>fails</li></ul>",
                                   "2026-12-11T06:08:55.077Z", MATE, [ME], self.due.get(item, -1), -1, 0]}),
                    "userDisplayName": {ME: "rahul pt", MATE: "Jacob Tom"}}
        if path.endswith("/sprints/"):
            assert q["type"] == "[1,2]"
            return _tbl("sprint", ["sprintName"], {"110": ["Sprint 2"]} if "/projects/11/" in path else {})
        if path.endswith("/item/") and "/sprints/" in path:
            assert json.loads(q["filter"])["I-owner"] == [ME] and q["subitem"] == "true"
            cols = ["itemName", "itemNo", "statusId", "projPriorityId", "ownerId", "projItemTypeId"]
            rows = {
                "110": {"7001": [" Checkout fails  on saved cards", "4821", self.statuses["7001"], "400", [ME, MATE], "300"],
                        "7002": ["Password reset email not sent", "4835", self.statuses["7002"], "400", [ME], "300"],
                        "7003": ["Shipped already", "99", self.statuses["7003"], "401", [ME], "301"],
                        "7004": ["Waiting for QA", "4700", self.statuses["7004"], "401", [ME], "301"]},
                "119": {"7005": ["Update onboarding copy", "4812", self.statuses["7005"], "401", [ME], "301"]},
            }.get(path.split("/sprints/")[1].split("/")[0], {})
            return _tbl("item", cols, rows)
        if path.endswith("/timesheet/"):
            assert q["logtypes"] == "[0]" and q["listviewtype"] == "0"
            cols = ["tLogId", "logEntityId", "logDate", "logTime", "Owner"]
            rows = {"1": ["1", "7001", f"{TODAY}T18:29:59.999Z", "4980000", ME],        # 83 min today
                    "2": ["2", "7003", f"{TODAY}T18:29:59.999Z", "1800000", ME],        # 30 min on a closed ticket
                    "3": ["3", "7001", f"{TODAY}T18:29:59.999Z", "3600000", MATE],      # a teammate's
                    "4": ["4", "7001", f"{YESTERDAY}T18:29:59.999Z", "7200000", ME],
                    **self.new_logs} if "/projects/11/" in path else {}
            return _tbl("log", cols, rows)
        if path == f"{p}/timer/":
            if not self.timer_list:
                return {"status": "failed", "code": 7700, "message": "Invalid CSRF Token"}
            assert q["action"] == "timer" and q["userid"] == ME
            want_paused = q["timerType"] == "1"
            mine = [t for t in self.timers.values() if t["ispaused"] == want_paused and t["createdby"] == ME]
            if not mine:
                return {"Admin": "False", "status": "success"}
            return {"status": "success", "integ_prop": {"integlist": "1", "itemaddedvia": "0"}, "ItemIntegObj": {},
                    "timers": [{k: v for k, v in t.items() if not k.startswith("_")} for t in mine]}
        if path.endswith("/timer/") and q.get("action") == "itemtimer":
            ids = json.loads(q["itemIdArr"])
            rows = {tid: [tid, t["starttime"], t["ispaused"], t["createdby"], t["_item"]]
                    for tid, t in self.timers.items() if t["_item"] in ids}
            if not rows:
                return {"hasAddPerm": True, "status": "success"}
            return {"status": "success", "timer_prop": {"itemClockId": 0, "start_time": 1, "ispaused": 2, "ownerId": 3, "timerItemId": 4},
                    "timerJObj": rows,
                    "pausedDetails": {tid: {"totalPausedTime": t["totalpausedtime"], **({"pausedOn": t["pausedon"]} if t["ispaused"] else {})}
                                      for tid, t in self.timers.items() if tid in rows}}
        if path.endswith("/starttimer/"):
            assert form["forcestart"] == "false" and "action" not in form
            if self.refuse_start:
                return {"message": self.refuse_start, "status": "failed"}
            item = path.split("/item/")[1].split("/")[0]
            tid = self.add_timer(item, 0, started=int(form["time"]))
            return {"status": "success", "timerIds": [tid]}
        if "/timer/" in path and method == "POST":
            tid = path.rstrip("/").split("/")[-1]
            t, at = self.timers[tid], int(form["time"])
            if form["action"] == "pause":
                t.update(ispaused=True, pausedon=str(at))
            elif form["action"] == "resume":
                assert form["forcestart"] == "false"
                t.update(ispaused=False, totalpausedtime=str(int(t["totalpausedtime"]) + at - int(t["pausedon"])), pausedon="-1")
            else:
                assert form["action"] == "stop" and form["forcestop"] == "false"
                del self.timers[tid]
                return {"status": "success", "message": self.stop_message}
            return {"status": "success"}
        if method == "POST" and "/item/" in path:  # change an item
            assert "action" not in form
            self.statuses[path.rstrip("/").split("/")[-1]] = form["statusid"]
            return {"status": "success"}
        raise AssertionError(f"unexpected call {method} {path} {q}")


class World:
    def __init__(self, tmp_path, **cfg):
        self.zoho = Zoho()
        self.clock = {"ms": NOW, "mono": 1000.0}
        self.http = httpx.AsyncClient(transport=self.zoho.transport())

        async def sleep(s: float) -> None:
            self.clock["mono"] += s

        self.api = Sprints(self.http, "cid", "secret", cfg.pop("refresh_token", "rt"), sleep=sleep,
                           clock=lambda: self.clock["mono"])
        self.hub = Hub()
        self.c = ZohoCollector(
            Store(tmp_path / "t.db"),
            ZohoCfg(client_id="cid", client_secret="secret", refresh_token="rt", team_id=T, user_id=ME, zuid=ZUID, **cfg),
            CsapCfg(), http=self.http, api=self.api, now=lambda: self.clock["ms"], opener=self.open)
        self.c.hub = self.hub
        self.opened: list[str] = []

    async def open(self, url: str) -> tuple[int, str]:
        self.opened.append(url)
        return 0, ""

    def data(self) -> dict:
        return json.loads(self.hub.latest["zoho"])["data"]

    def tickets(self) -> dict[str, dict]:
        return {t["key"]: t for t in self.data()["tickets"]}

    def sent(self, method: str, tail: str) -> list[dict]:
        return [params for m, path, params in self.zoho.calls if m == method and path.endswith(tail)]


@pytest.fixture
def w(tmp_path, monkeypatch):
    monkeypatch.setattr(zc, "AFTER_STOP_S", 0)
    return World(tmp_path)


async def _settle():
    for _ in range(5):
        await asyncio.sleep(0)


# ------------------------------------------------------------------ the client


async def test_a_refused_token_is_refreshed_once(w):
    w.zoho.expired = True
    assert [p.name for p in await w.api.projects(T)] == ["Storefront", "Admin panel"]
    assert w.zoho.tokens == 2
    assert [p.prefix for p in await w.api.projects(T)] == ["SF", "AP"]
    assert w.zoho.tokens == 2  # the new one is kept


async def test_a_dead_sign_in_is_an_auth_error(tmp_path):
    world = World(tmp_path, refresh_token="dead")
    with pytest.raises(ZohoError) as e:
        await world.api.projects(T)
    assert e.value.kind == "auth" and e.value.code == "invalid_code"


async def test_background_calls_are_spaced_but_button_presses_are_not(w):
    start = w.clock["mono"]
    for _ in range(16):
        await w.api.teams()
    assert 19 <= w.clock["mono"] - start <= 21  # past the first ten, one every 3.3 seconds
    before = w.clock["mono"]
    await w.api.call("GET", "/teams/", user=True)
    assert w.clock["mono"] == before


async def test_finds_the_workspace_and_me(w):
    who = await find_identity(w.api)
    assert (who.team_id, who.team_name) == (T, "codesap")
    assert who.user is not None and (who.user.id, who.user.zuid, who.user.name) == (ME, ZUID, "rahul pt")


# ------------------------------------------------------------------ the collector


async def test_sweep_lists_my_open_tickets_with_todays_time(w):
    await w.c.sweep()
    d, t = w.data(), w.tickets()
    assert d["status"] == "ok" and d["target_min"] == 480
    assert set(t) == {"#4821", "#4835", "#4812"}  # not the closed one, not the one in QA Review
    assert (t["#4821"]["status"], t["#4821"]["project"], t["#4821"]["priority"], t["#4821"]["today_min"]) == \
        ("progress", "Storefront", "high", 83)
    assert (t["#4835"]["status"], t["#4812"]["priority"], t["#4835"]["today_min"]) == ("todo", "low", 0)
    assert d["other_today_min"] == 30  # logged on the ticket that's closed now
    assert d["tickets"][0]["key"] == "#4821"  # worked on today: first
    assert d["timer"] is None
    assert (t["#4821"]["title"], t["#4821"]["status_name"], t["#4821"]["type"], t["#4821"]["sprint"]) == \
        ("Checkout fails on saved cards", "In progress", "Bug", "Sprint 2")
    assert (t["#4812"]["status_name"], t["#4812"]["type"], t["#4812"]["sprint"]) == ("To do", "Task", "Backlog")
    assert d["syncing"] is None and d["synced_at"] == NOW
    # kept for the next start
    cached = w.c.store.get(zc.CACHE_KEY)
    assert {x["number"] for x in cached["items"]} == {"4821", "4835", "4812"} and cached["v"] == 2


async def test_skip_statuses_can_be_emptied(tmp_path):
    world = World(tmp_path, skip_statuses=[])
    await world.c.sweep()
    assert world.tickets()["#4700"]["status"] == "progress"


async def test_my_running_timer_is_matched_to_its_ticket(w):
    await w.c.sweep()
    w.zoho.add_timer("7001", 4821)
    w.zoho.add_timer("7002", 4835, owner=MATE)  # a teammate's timer on a shared ticket: not mine
    await w.c.refresh_timer()
    timer = w.data()["timer"]
    assert timer == {"ticket_id": "7001", "running": True, "elapsed_ms": 2_537_000, "at": NOW}
    assert w.data()["tickets"][0]["id"] == "7001"


async def test_a_paused_timer_shows_as_paused_and_a_stranger_ticket_still_shows(w):
    await w.c.sweep()
    w.zoho.add_timer("7999", 31, paused_on=NOW - 60_000, started=NOW - 660_000)
    await w.c.refresh_timer()
    d = w.data()
    assert d["timer"]["running"] is False and d["timer"]["elapsed_ms"] == 600_000
    extra = next(t for t in d["tickets"] if t["id"] == d["timer"]["ticket_id"])
    assert (extra["key"], extra["status"]) == ("#31", "progress")
    with pytest.raises(ActionError) as e:  # its ids aren't known, so the phone can't drive it
        await w.c._toggle({}, _noop)
    assert "Zoho Sprints" in e.value.message


async def test_play_on_another_ticket_stops_the_old_timer_and_starts_the_new(w):
    await w.c.sweep()
    old = w.zoho.add_timer("7001", 4821)
    await w.c.refresh_timer()
    r = await w.c._start({"id": "7002"}, _noop)
    assert r["message"] == "Logged 42m to #4821. Timer started on #4835"
    assert w.sent("POST", f"/item/7001/timer/{old}/")[-1]["action"] == "stop"
    assert w.sent("POST", "/item/7002/starttimer/") == [{"forcestart": "false", "time": str(NOW)}]
    # the To do ticket moved to In progress (never to QA Review)
    assert w.sent("POST", "/sprints/110/item/7002/") == [{"statusid": "101"}]
    d, t = w.data(), w.tickets()
    assert d["timer"]["ticket_id"] == "7002" and d["timer"]["running"] and d["timer"]["elapsed_ms"] == 0
    assert t["#4835"]["status"] == "progress"
    assert t["#4821"]["today_min"] == 83 + 42  # counted at once, before Zoho's log is read
    await _settle()


async def test_pause_resume_and_stop(w):
    await w.c.sweep()
    w.zoho.add_timer("7001", 4821)
    await w.c.refresh_timer()
    assert (await w.c._toggle({}, _noop))["message"] == "Timer paused"
    assert w.data()["timer"]["running"] is False
    w.clock["ms"] += 600_000  # ten minutes paused
    assert (await w.c._start({"id": "7001"}, _noop))["message"] == "Timer resumed"  # play on the same ticket
    assert w.data()["timer"] == {"ticket_id": "7001", "running": True, "elapsed_ms": 2_537_000, "at": NOW + 600_000}
    assert (await w.c._stop({}, _noop))["message"] == "Logged 42m to #4821"
    assert w.data()["timer"] is None and not w.zoho.timers
    with pytest.raises(ActionError):
        await w.c._stop({}, _noop)
    await _settle()


async def test_a_stopped_timers_time_is_counted_once(w):
    await w.c.sweep()
    w.zoho.add_timer("7001", 4821)
    await w.c.refresh_timer()
    await w.c._stop({}, _noop)  # 42 min, on a ticket that has 83 min from earlier today
    assert w.sent("POST", "/item/7001/timer/880001/") == [{"action": "stop", "time": str(NOW), "forcestop": "false"}]
    assert not [c for c in w.zoho.calls if c[0] == "POST" and "/timesheet/" in c[1]]  # the agent adds no log of its own
    assert w.tickets()["#4821"]["today_min"] == 125
    await w.c._read_logs("11")  # Zoho hasn't written its log yet: no dip
    w.c._publish()
    assert w.tickets()["#4821"]["today_min"] == 125
    w.zoho.new_logs["9"] = ["9", "7001", f"{TODAY}T18:29:59.999Z", str(42 * 60_000), ME]
    await w.c._read_logs("11")  # now it has: the same 42 min, not counted twice
    w.c._publish()
    assert w.tickets()["#4821"]["today_min"] == 125 and not w.c.just_logged
    await _settle()


async def test_time_stopped_on_a_ticket_outside_the_list_is_not_doubled_either(w):
    await w.c.sweep()
    w.zoho.add_timer("7004", 4700)  # the QA Review ticket: mine, but off the page
    w.zoho.timers["880001"].update(itemId="7004", projectId="11")
    await w.c.refresh_timer()
    assert (await w.c._stop({}, _noop))["message"] == "Logged 42m to #4700"
    assert w.data()["other_today_min"] == 30 + 42
    w.zoho.new_logs["9"] = ["9", "7004", f"{TODAY}T18:29:59.999Z", str(42 * 60_000), ME]
    await w.c._read_logs("11")
    w.c._publish()
    assert w.data()["other_today_min"] == 30 + 42 and not w.c.just_logged
    await _settle()


async def test_a_timer_under_a_minute_logs_nothing(w):
    await w.c.sweep()
    await w.c._start({"id": "7005"}, _noop)
    w.clock["ms"] += 30_000
    w.zoho.stop_message = "The timer has recorded a time lesser than a minute. This will not be saved."
    assert (await w.c._stop({}, _noop))["message"] == "Timer stopped. Under a minute, so nothing was logged"
    assert w.tickets()["#4812"]["today_min"] == 0


async def test_start_takes_over_my_own_timer_when_zoho_says_one_exists(w):
    await w.c.sweep()
    mine = w.zoho.add_timer("7002", 4835, paused_on=NOW - 120_000, started=NOW - 720_000)
    w.zoho.add_timer("7002", 4835, owner=MATE)
    w.zoho.refuse_start = "Stop already running timer for this item before trying to start."
    r = await w.c._start({"id": "7002"}, _noop)
    assert r["message"] == "Timer started on #4835"
    assert w.sent("POST", f"/item/7002/timer/{mine}/")[-1]["action"] == "resume"
    assert w.data()["timer"] == {"ticket_id": "7002", "running": True, "elapsed_ms": 600_000, "at": NOW}


async def test_start_fails_cleanly_when_zoho_refuses_for_another_reason(w):
    await w.c.sweep()
    w.zoho.refuse_start = "You do not have permission."
    with pytest.raises(ActionError) as e:
        await w.c._start({"id": "7002"}, _noop)
    assert e.value.message == "Zoho didn't start the timer. Try again"
    assert w.data()["timer"] is None
    with pytest.raises(ActionError) as e:
        await w.c._start({"id": "nope"}, _noop)
    assert e.value.code == "bad_request"


async def test_falls_back_to_per_ticket_timers_when_the_list_is_website_only(w):
    await w.c.sweep()
    w.zoho.timer_list = False
    w.zoho.add_timer("7001", 4821, owner=MATE)
    mine = w.zoho.add_timer("7005", 4812, started=NOW - 300_000)
    await w.c.refresh_timer()
    assert w.c.global_timers is False
    assert w.data()["timer"] == {"ticket_id": "7005", "running": True, "elapsed_ms": 300_000, "at": NOW}
    assert w.c.timer.id == mine and w.c.timer.project_id == "11"
    assert (await w.c._toggle({}, _noop))["message"] == "Timer paused"


async def test_buttons_can_be_turned_off_and_a_dead_sign_in_is_reported(tmp_path):
    world = World(tmp_path, timer_control=False)
    await world.c.sweep()
    with pytest.raises(ActionError) as e:
        await world.c._start({"id": "7002"}, _noop)
    assert e.value.code == "forbidden"
    world.c._failed("ticket sweep", ZohoError("auth", "", code="invalid_code"))
    assert world.data() == {"status": "error", "message": zc.SIGNIN_MSG}


async def test_office_time_comes_from_attendance(w):
    from deskpanel_agent.collectors.csap import Attendance

    w.c.att = Attendance(check_in=NOW - 323 * 60_000, worked_ms=285 * 60_000, at=NOW, is_in=True, break_ms=38 * 60_000)
    w.c._publish()
    d = w.data()
    assert (d["check_in"], d["office_ms"], d["office_at"], d["office_in"], d["break_min"], d["shift_min"]) == \
        (NOW - 323 * 60_000, 285 * 60_000, NOW, True, 38, 480)


async def test_restart_shows_the_last_ticket_list_at_once(w, tmp_path):
    await w.c.sweep()
    again = ZohoCollector(w.c.store, w.c.cfg, CsapCfg(), http=w.http, api=w.api, now=lambda: NOW)
    hub = Hub()
    again.hub = hub
    w.zoho.calls.clear()
    await again.setup()
    d = json.loads(hub.latest["zoho"])["data"]
    assert d["status"] == "ok" and {t["key"] for t in d["tickets"]} == {"#4821", "#4835", "#4812"}
    assert d["timer"] is None and d["synced_at"] == NOW
    first = next(t for t in d["tickets"] if t["key"] == "#4821")
    assert first["today_min"] == 83 and d["other_today_min"] == 30  # today's logs are remembered too
    assert (first["status_name"], first["sprint"], first["project"]) == ("In progress", "Sprint 2", "Storefront")
    assert not w.zoho.calls  # all from the Store
    # the page works at once: a ticket opens and a timer starts before Zoho has been read again
    assert (await again._ticket({"id": "7002"}, _noop))["statuses"][1]["name"] == "In progress"
    assert (await again._start({"id": "7002"}, _noop))["message"] == "Timer started on #4835"
    assert [t["id"] for t in json.loads(hub.latest["zoho"])["data"]["tickets"]].count("7002") == 1
    # the first read after a restart is the quick one: my projects only, statuses not asked for again
    assert again._sweeps % zc.FULL_EVERY != 0
    w.zoho.statuses["7005"] = "102"  # closed meanwhile
    w.zoho.calls.clear()
    await again.sweep(full=False)
    paths = [path for _m, path, _p in w.zoho.calls]
    assert not any(p.endswith(("/itemstatus/", "/priority/", "/itemtype/")) or "/projects/12/" in p for p in paths)
    assert {t["key"] for t in json.loads(hub.latest["zoho"])["data"]["tickets"]} == {"#4821", "#4835"}
    # statuses older than a day are read again
    again.meta["11"].at -= zc.META_S + 1
    w.zoho.calls.clear()
    await again.sweep(full=False)
    assert any(path.endswith("/itemstatus/") for _m, path, _p in w.zoho.calls)
    # a cache from before backlogs were read: shown, but everything is read again, all projects
    old = json.loads(json.dumps(w.c.store.get(zc.CACHE_KEY)))
    for m in old["meta"].values():
        del m["backlog"]
    fresh = ZohoCollector(w.c.store, w.c.cfg, CsapCfg(), http=w.http, api=w.api, now=lambda: NOW)
    assert fresh._restore(old) is True and fresh._sweeps == 0 and all(m.at == 0 for m in fresh.meta.values())
    # an old or broken cache is ignored
    assert again._restore({"tickets": []}) is False and again._restore({"v": 2, "projects": "x"}) is False


# ------------------------------------------------------------------ signing in


async def test_zoho_login_saves_the_connection_and_check_reads_it(tmp_path, monkeypatch, capsys):
    import tomllib

    from deskpanel_agent import work_login
    from deskpanel_agent.config import home_dir

    zoho = Zoho()
    real = httpx.AsyncClient
    monkeypatch.setattr(work_login.httpx, "AsyncClient", lambda **kw: real(transport=zoho.transport()))

    async def no_wait(self, user):
        return None

    monkeypatch.setattr(Sprints, "_pace", no_wait)  # the pacing has its own test
    assert await work_login._zoho_login("cid", "secret", "one-time-code") == 0
    saved = tomllib.loads((home_dir() / "config.toml").read_text())["zoho"]
    assert saved == {"client_id": "cid", "client_secret": "secret", "refresh_token": saved["refresh_token"],
                     "team_id": T, "user_id": ME, "zuid": ZUID}
    out = capsys.readouterr().out
    assert "Connected as rahul pt in codesap" in out and "secret" not in out.replace("Client Secret", "")

    zoho.add_timer("7001", 4821, started=int(__import__("time").time() * 1000) - 600_000)
    assert await work_login._zoho_check() == 0
    out = capsys.readouterr().out
    assert "In progress (1)" in out and "To do (2)" in out and "#4821" in out
    assert "Timer: running at 10m on #4821" in out and "Nothing was changed" in out
    assert not [c for c in zoho.calls if c[0] != "GET"]  # the check only reads


# ------------------------------------------------------------------ reading and changing a ticket


async def test_the_page_is_told_what_is_being_read(w):
    seen = []
    publish = w.hub.publish
    w.hub.publish = lambda topic, data: (seen.append(getattr(data, "syncing", None)), publish(topic, data))[1]
    await w.c.sweep()
    assert seen[0] == "your projects" and "Storefront" in seen and "Admin panel" in seen and seen[-1] is None


async def test_the_quick_sweep_reads_only_projects_i_have_tickets_in(w):
    await w.c.sweep()
    w.zoho.calls.clear()
    await w.c.sweep(full=False)
    paths = [path for _m, path, _p in w.zoho.calls]
    assert any("/projects/11/" in p for p in paths) and not any("/projects/12/" in p for p in paths)
    assert not any(p.endswith(("/itemstatus/", "/priority/", "/itemtype/", "/projects/")) for p in paths)  # kept for a day
    assert any(p.endswith("/sprints/119/item/") for p in paths)  # the backlog is read every time


async def test_opening_a_ticket_reads_it_in_full(w):
    await w.c.sweep()
    w.zoho.due["7002"] = NOW
    d = await w.c._ticket({"id": "7002"}, _noop)
    assert d["description"] == "Steps to reproduce\n1. Open the cart & pay\n• fails"
    assert (d["created_by"], d["owners"], d["priority"], d["due"], d["start"], d["points"]) == \
        ("Jacob Tom", ["rahul pt"], "High", TODAY, None, None)
    assert [(x["name"], x["kind"]) for x in d["statuses"]] == \
        [("To do", "todo"), ("In progress", "progress"), ("QA Review", "progress"), ("Done", "done")]
    assert d["status_id"] == "100" and d["can_change"] is True
    assert w.tickets()["#4835"]["due"] == TODAY  # the list learns the due date too
    with pytest.raises(ActionError):
        await w.c._ticket({"id": "nope"}, _noop)


async def test_opening_a_ticket_notices_a_status_changed_on_the_website(w):
    await w.c.sweep()
    w.zoho.statuses["7002"] = "102"  # someone closed it in Zoho
    d = await w.c._ticket({"id": "7002"}, _noop)
    assert d["status_id"] == "102" and "#4835" not in w.tickets()


async def test_changing_the_status(w):
    await w.c.sweep()
    r = await w.c._status({"id": "7002", "status_id": "101"}, _noop)
    assert r == {"message": "#4835 moved to In progress", "gone": False}
    assert w.sent("POST", "/sprints/110/item/7002/") == [{"statusid": "101"}]
    assert (w.tickets()["#4835"]["status"], w.tickets()["#4835"]["status_name"]) == ("progress", "In progress")
    assert (await w.c._status({"id": "7002", "status_id": "101"}, _noop))["message"] == "#4835 is already in In progress"
    # QA Review and Done both take it off the page
    assert (await w.c._status({"id": "7002", "status_id": "103"}, _noop)) == {"message": "#4835 moved to QA Review", "gone": True}
    assert "#4835" not in w.tickets()
    assert (await w.c._status({"id": "7005", "status_id": "102"}, _noop))["gone"] is True
    with pytest.raises(ActionError) as e:
        await w.c._status({"id": "7001", "status_id": "999"}, _noop)
    assert "workflow" in e.value.message


async def test_a_ticket_with_the_timer_on_it_cannot_be_closed(w):
    await w.c.sweep()
    w.zoho.add_timer("7001", 4821)
    await w.c.refresh_timer()
    with pytest.raises(ActionError) as e:
        await w.c._status({"id": "7001", "status_id": "102"}, _noop)
    assert e.value.message == "Stop the timer on this ticket first"
    assert not w.sent("POST", "/sprints/110/item/7001/")


async def test_sync_now_and_read_only_phones(tmp_path, w):
    assert (await w.c._sync({}, _noop))["message"] == "Syncing with Zoho"
    assert w.c._sync_now.is_set() and w.c._kick.is_set()
    w.c.syncing = "Storefront"
    assert (await w.c._sync({}, _noop))["message"] == "Already syncing"
    locked = World(tmp_path / "ro", timer_control=False)
    await locked.c.sweep()
    assert (await locked.c._ticket({"id": "7002"}, _noop))["can_change"] is False  # reading is fine
    with pytest.raises(ActionError) as e:
        await locked.c._status({"id": "7002", "status_id": "101"}, _noop)
    assert e.value.code == "forbidden"


async def test_open_in_zoho_opens_the_tickets_page_on_the_laptop(w):
    await w.c.sweep()
    r = await w.c._open_page({"id": "7002"}, _noop)
    assert r["message"] == "Opened #4835 on the laptop"
    assert w.opened == ["https://sprints.zoho.in/workspace/codesap#P38/itemdetails/I4835/details"]
    await w.c._open_page({"id": "7005"}, _noop)  # the workspace's address is asked for once
    assert len(w.sent("GET", "/teams/")) == 1 and w.opened[-1].endswith("#P38/itemdetails/I4812/details")
    with pytest.raises(ActionError):
        await w.c._open_page({"id": "nope"}, _noop)


async def test_open_in_zoho_never_hands_the_browser_a_strange_address(w):
    await w.c.sweep()
    w.zoho.base_url = "https://example.com/x?"
    with pytest.raises(ActionError) as e:
        await w.c._open_page({"id": "7002"}, _noop)
    assert "address" in e.value.message and not w.opened
