"""CSAP Suite attendance → time in the office."""
import httpx
import pytest

from deskpanel_agent.collectors.csap import CsapAuthError, fetch_attendance, fetch_check_in, parse_check_in, parse_home

NOW = 1_797_590_000_000  # some afternoon


def _iso(ms: int) -> str:
    import datetime as dt
    return dt.datetime.fromtimestamp(ms / 1000, dt.timezone(dt.timedelta(hours=5, minutes=30))).isoformat()


def _punch(minutes_ago: int, kind: str) -> dict:
    return {"time": "", "time_iso": _iso(NOW - minutes_ago * 60_000), "label": kind, "type": kind,
            "work_mode": "OFFICE", "source": "BIOMETRIC"}


def test_punched_in_with_one_break():
    # in 5h 23m ago, out for 38 min, back in: newest first, as the server sends them
    body = {"status": True, "is_currently_in": True, "total_worked_seconds": 285 * 60,
            "punches": [_punch(54, "IN"), _punch(92, "OUT"), _punch(323, "IN")]}
    a = parse_home(body, NOW)
    assert a.check_in == NOW - 323 * 60_000
    assert a.worked_ms == 285 * 60_000 and a.at == NOW and a.is_in
    assert a.break_ms == 38 * 60_000


def test_out_right_now_counts_the_running_break():
    body = {"is_currently_in": False, "total_worked_seconds": 3600,
            "punches": [_punch(10, "OUT"), _punch(70, "IN")]}
    a = parse_home(body, NOW)
    assert not a.is_in and a.break_ms == 10 * 60_000 and a.check_in == NOW - 70 * 60_000


def test_live_status_shape_and_empty_day():
    a = parse_home({"live_status": {"is_currently_in": True, "total_worked_seconds": "120",
                                    "total_break_seconds": 300, "check_in_iso": _iso(NOW - 600_000)},
                    "punches": []}, NOW)
    assert a.is_in and a.worked_ms == 120_000 and a.break_ms == 300_000 and a.check_in == NOW - 600_000
    nothing = parse_home({"status": True, "punches": [], "total_worked_seconds": 0, "is_currently_in": False}, NOW)
    assert nothing.check_in is None and nothing.worked_ms == 0 and not nothing.is_in
    assert parse_home("garbage", NOW).check_in is None


async def test_fetch_sends_the_token_and_reports_a_refused_one():
    seen = {}

    def handler(req: httpx.Request) -> httpx.Response:
        seen["auth"] = req.headers.get("authorization")
        seen["url"] = str(req.url)
        if req.headers.get("authorization") != "Token good":
            return httpx.Response(401, json={"detail": "Invalid token."})
        return httpx.Response(200, json={"is_currently_in": True, "total_worked_seconds": 60, "punches": []})

    async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as c:
        a = await fetch_attendance(c, "good", NOW)
        assert a.worked_ms == 60_000 and seen["url"] == "https://app.csapsuite.com/api/employee/home/"
        with pytest.raises(CsapAuthError):
            await fetch_attendance(c, "bad", NOW)


def test_csap_login_keeps_only_the_token(monkeypatch, capsys):
    import tomllib

    from deskpanel_agent import work_login
    from deskpanel_agent.config import home_dir

    def handler(req: httpx.Request) -> httpx.Response:
        import json
        body = json.loads(req.content)
        if body != {"username": "rahul", "password": "pw"}:
            return httpx.Response(400, json={"status": False})
        return httpx.Response(200, json={"status": True, "token": "tok123", "session_data": {"employee_name": "Rahul"}})

    real = httpx.Client
    monkeypatch.setattr(work_login.httpx, "Client", lambda **kw: real(transport=httpx.MockTransport(handler)))
    monkeypatch.setattr("builtins.input", lambda _p: "rahul")
    monkeypatch.setattr(work_login.getpass, "getpass", lambda _p: "pw")
    home_dir().mkdir(parents=True, exist_ok=True)
    assert work_login.csap_login() == 0
    assert tomllib.loads((home_dir() / "config.toml").read_text())["csap"] == {"token": "tok123"}
    out = capsys.readouterr().out
    assert "Signed in as Rahul" in out and "tok123" not in out and "pw" not in out
    monkeypatch.setattr(work_login.getpass, "getpass", lambda _p: "wrong")
    assert work_login.csap_login() == 1


async def test_first_check_in_comes_from_the_attendance_log():
    # the home answer only has the last two punches: out for lunch, back in
    home = {"is_currently_in": True, "total_worked_seconds": 258 * 60,
            "punches": [_punch(10, "IN"), _punch(42, "OUT")]}
    log = {"status": True, "today": {"date": "2026-12-18", "check_in": "09:19 AM", "check_in_iso": _iso(NOW - 300 * 60_000)}}

    def handler(req: httpx.Request) -> httpx.Response:
        return httpx.Response(200, json=log if "attendance-log" in str(req.url) else home)

    async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as c:
        assert (await fetch_attendance(c, "t", NOW)).check_in == NOW - 10 * 60_000  # all the punches say
        first = await fetch_check_in(c, "t", "2026-12-18")
        assert first == NOW - 300 * 60_000
        a = await fetch_attendance(c, "t", NOW, first)
        assert a.check_in == first and a.worked_ms == 258 * 60_000 and a.break_ms == 42 * 60_000 and a.is_in
        assert await fetch_check_in(c, "t", "2026-12-19") is None  # yesterday's log is not today's check-in
    assert parse_check_in({"today": {"date": "2026-12-18", "check_in_iso": None}}, "2026-12-18") is None
    assert parse_check_in("junk", "2026-12-18") is None
