"""Time in the office, from CSAP Suite attendance (the same calls the CSAP timer app makes).

`GET https://app.csapsuite.com/api/employee/home/` with `Authorization: Token …` gives today's
punches, the seconds worked so far and whether you're punched in right now. The token comes from
`deskpanel-agent csap-login` (username + password once; only the token is kept, in
~/.deskpanel/config.toml, 0600). It is never logged.
"""
from __future__ import annotations

import datetime as dt
from dataclasses import dataclass
from typing import Any

BASE_URL = "https://app.csapsuite.com/api"
LOGIN_MSG = "Run `deskpanel-agent csap-login` on the laptop to show your time in the office."
EXPIRED_MSG = "The CSAP sign-in expired. Run `deskpanel-agent csap-login` on the laptop again."


class CsapAuthError(Exception):
    """The token was refused (signed out, password changed)."""


@dataclass
class Attendance:
    check_in: int | None   # first punch in today, epoch ms
    worked_ms: int         # time punched in so far, at `at`
    at: int                # when worked_ms was true (epoch ms, this machine's clock)
    is_in: bool            # punched in right now: worked_ms keeps counting
    break_ms: int          # gaps between a punch out and the next punch in (and the one running now)


def _ms(iso: Any) -> int | None:
    if not isinstance(iso, str) or not iso.strip():
        return None
    try:
        t = dt.datetime.fromisoformat(iso.strip().replace("Z", "+00:00"))
    except ValueError:
        return None
    if t.tzinfo is None:
        t = t.astimezone()  # no offset: the laptop's own timezone
    return int(t.timestamp() * 1000)


def _num(v: Any) -> float:
    try:
        return float(v)
    except (TypeError, ValueError):
        return 0.0


def parse_home(data: Any, now_ms: int) -> Attendance:
    """The `/employee/home/` body → today's attendance. Accepts both shapes the server has sent:
    the values at the top level, or under `live_status`."""
    data = data if isinstance(data, dict) else {}
    live = data.get("live_status") if isinstance(data.get("live_status"), dict) else {}
    emp = data.get("employee") if isinstance(data.get("employee"), dict) else {}
    is_in = bool(next((v for v in (live.get("is_currently_in"), data.get("is_currently_in"),
                                   emp.get("is_currently_in")) if v is not None), False))
    worked = _num(live.get("total_worked_seconds", data.get("total_worked_seconds")))
    # punches arrive newest first: (time, IN | OUT), oldest first here
    punches = sorted(
        (t, str(p.get("type", "IN")).upper())
        for p in (data.get("punches") or []) if isinstance(p, dict)
        for t in [_ms(p.get("time_iso"))] if t is not None
    )
    check_in = next((t for t, kind in punches if kind == "IN"), None) or _ms(live.get("check_in_iso"))
    breaks = sum(max(0, b[0] - a[0]) for a, b in zip(punches, punches[1:]) if a[1] == "OUT" and b[1] == "IN")
    if not punches and live.get("total_break_seconds") is not None:
        breaks = int(_num(live.get("total_break_seconds")) * 1000)
    elif punches and not is_in and punches[-1][1] == "OUT":
        breaks += max(0, now_ms - punches[-1][0])  # out right now
    return Attendance(check_in=check_in, worked_ms=int(worked * 1000), at=now_ms, is_in=is_in, break_ms=int(breaks))


async def fetch_attendance(client, token: str, now_ms: int) -> Attendance:
    """One read of today's attendance. Raises CsapAuthError on 401 / 403, httpx errors otherwise."""
    r = await client.get(f"{BASE_URL}/employee/home/",
                         headers={"Authorization": f"Token {token}", "Content-Type": "application/json"})
    if r.status_code in (401, 403):
        raise CsapAuthError()
    r.raise_for_status()
    return parse_home(r.json(), now_ms)
