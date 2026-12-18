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
            return {"status": "success", "portals": [{"zsoid": T, "orgName": "codesap"}], "myTeamId": T}
        if path == f"{p}/projects/":
            return {**_tbl("project", ["projName", "backlogId"], {"11": ["Storefront", "119"], "12": ["Admin panel", "129"]}),
                    "prefixObj": {"11": "SF", "12": "AP"}}
        if path.endswith("/users/"):
            return {**_tbl("user", ["displayName", "emailId", "iamUserId"],
                           {ME: ["rahul pt", "me@example.com", ZUID], MATE: ["Jacob Tom", "j@example.com", "95002"]}),
                    "zsuserIdvsZUID": {ME: ZUID}}
        if path.endswith("/itemstatus/"):
            return _tbl("status", ["statusName", "statusType", "sortOrder"],
                        {"100": ["To do", 0, 1], "103": ["QA Review", 2, 2], "101": ["In progress", 2, 3], "102": ["Done", 1, 4]})
        if path.endswith("/priority/"):
            return _tbl("priority", ["priorityName"], {"400": ["High"], "401": ["Low"], "402": ["None"]})
        if path.endswith("/sprints/"):
            assert q["type"] == "[1,2]"
            return _tbl("sprint", ["sprintName"], {"110": ["Sprint 2"]} if "/projects/11/" in path else {})
        if path.endswith("/item/") and "/sprints/" in path:
            assert json.loads(q["filter"])["I-owner"] == [ME] and q["subitem"] == "true"
            cols = ["itemName", "itemNo", "statusId", "projPriorityId", "ownerId"]
            rows = {
                "110": {"7001": ["Checkout fails on saved cards", "4821", self.statuses["7001"], "400", [ME, MATE]],
                        "7002": ["Password reset email not sent", "4835", self.statuses["7002"], "400", [ME]],
                        "7003": ["Shipped already", "99", self.statuses["7003"], "401", [ME]],
                        "7004": ["Waiting for QA", "4700", self.statuses["7004"], "401", [ME]]},
                "119": {"7005": ["Update onboarding copy", "4812", self.statuses["7005"], "401", [ME]]},
            }.get(path.split("/sprints/")[1].split("/")[0], {})
            return _tbl("item", cols, rows)
        if path.endswith("/timesheet/"):
            assert q["logtypes"] == "[0]" and q["listviewtype"] == "0"
            cols = ["tLogId", "logEntityId", "logDate", "logTime", "Owner"]
            rows = {"1": ["1", "7001", f"{TODAY}T18:29:59.999Z", "4980000", ME],        # 83 min today
                    "2": ["2", "7003", f"{TODAY}T18:29:59.999Z", "1800000", ME],        # 30 min on a closed ticket
                    "3": ["3", "7001", f"{TODAY}T18:29:59.999Z", "3600000", MATE],      # a teammate's
                    "4": ["4", "7001", f"{YESTERDAY}T18:29:59.999Z", "7200000", ME]} if "/projects/11/" in path else {}
            return _tbl("log", cols, rows)
        if path == f"{p}/timer/":
            if not self.timer_list:
                return {"status": "failed", "code": 7700, "message": "Invalid CSRF Token"}
            assert q["action"] == "timer" and q["userid"] == ME
            want_paused = q["timerType"] == "1"
            return {"status": "success", "timers": [
                {k: v for k, v in t.items() if not k.startswith("_")} for t in self.timers.values()
                if t["ispaused"] == want_paused and t["createdby"] == ME]}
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
            CsapCfg(), http=self.http, api=self.api, now=lambda: self.clock["ms"])
        self.c.hub = self.hub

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
    for _ in range(12):
        await w.api.teams()
    assert w.clock["mono"] - start >= 15  # past the first eight, one every five seconds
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
    # kept for the next start
    cached = w.c.store.get(zc.CACHE_KEY)
    assert {x["key"] for x in cached["tickets"]} == set(t) and cached["projects"] == ["11"]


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
    await again.setup()
    d = json.loads(hub.latest["zoho"])["data"]
    assert d["status"] == "ok" and {t["key"] for t in d["tickets"]} == {"#4821", "#4835", "#4812"}
    assert d["timer"] is None and all(t["today_min"] == 0 for t in d["tickets"])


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
