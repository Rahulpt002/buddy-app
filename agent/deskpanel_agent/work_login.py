"""`deskpanel-agent csap-login` and `deskpanel-agent zoho-login`: sign in once for the Zoho page.

CSAP Suite (time in the office): username + password, read with getpass and never stored; only
the token the server returns is kept.

Zoho Sprints (timer and tickets): a "Self Client" you create in Zoho's API console. Its client id,
secret and the refresh token made from a one-time grant code are kept; the grant code is not.

`deskpanel-agent zoho-check` reads everything once and prints it, changing nothing in Zoho.

Both write to ~/.deskpanel/config.toml (0600). Nothing secret is printed.
"""
from __future__ import annotations

import asyncio
import datetime as dt
import getpass
import json
import os
import tempfile
from pathlib import Path

import httpx

from .collectors.csap import BASE_URL as CSAP_URL
from .config import home_dir, load_config
from .hotspot_login import set_section


def _save(section: str, values: dict[str, str]) -> Path:
    path: Path = home_dir() / "config.toml"
    text = path.read_text() if path.exists() else ""
    path.write_text(set_section(text, section, values))
    os.chmod(path, 0o600)
    return path


def csap_login() -> int:
    print("Sign in to CSAP Suite (the same account as the CSAP app).")
    user = input("Username: ").strip()
    pw = getpass.getpass("Password: ")
    try:
        with httpx.Client(timeout=30, headers={"User-Agent": "DeskPanel"}) as c:
            r = c.post(f"{CSAP_URL}/user/app-login/", json={"username": user, "password": pw})
    except httpx.HTTPError as e:
        print(f"Couldn't reach CSAP Suite ({type(e).__name__}). Check the internet connection and try again.")
        return 1
    try:
        body = r.json()
    except ValueError:
        body = {}
    token = body.get("token") if isinstance(body, dict) else None
    if r.status_code != 200 or not body.get("status") or not isinstance(token, str) or not token:
        print("Sign-in failed. Check the username and password.")
        return 1
    path = _save("csap", {"token": token})
    session = body.get("session_data") if isinstance(body.get("session_data"), dict) else {}
    who = session.get("employee_name") or session.get("name") or user
    print(f"Signed in as {who}. Saved to {path}.")
    print("Restart the DeskPanel agent (or Remote Trackpad) to show your time in the office.")
    return 0


# ------------------------------------------------------------------ Zoho Sprints


def zoho_login() -> int:
    from .zoho_sprints import CONSOLE, SCOPES

    print("Connect Zoho Sprints. You need a Self Client; this takes about two minutes:\n")
    print(f"  1. Open {CONSOLE} and sign in with your work Zoho account.")
    print("  2. Add Client → Self Client → Create. (If you already have one, open it.)")
    print("  3. On the Client Secret tab, copy the Client ID and Client Secret.")
    print("  4. On the Generate Code tab, paste this as the Scope:\n")
    print("     " + ",".join(SCOPES) + "\n")
    print("     Time duration: 10 minutes. Description: DeskPanel. Create, pick your Sprints")
    print("     workspace when asked, and copy the code. It works once and only for those minutes.\n")
    # Shown as you paste them, so a bad paste is easy to spot. Clear the terminal afterwards.
    client_id = input("Client ID: ").strip()
    secret = input("Client Secret: ").strip()
    code = input("Grant code: ").strip()
    if not (client_id and secret and code):
        print("All three are needed.")
        return 2
    return asyncio.run(_zoho_login(client_id, secret, code))


async def _zoho_login(client_id: str, secret: str, code: str) -> int:
    from .zoho_sprints import Sprints, ZohoError, expires_in, find_identity, token_request

    cfg = load_config().zoho
    async with httpx.AsyncClient(headers={"User-Agent": "DeskPanel"}) as http:
        try:
            body = await token_request(http, {"grant_type": "authorization_code", "client_id": client_id,
                                              "client_secret": secret, "code": code})
        except ZohoError as e:
            why = {
                "invalid_client_secret": "The Client Secret doesn't belong to that Client ID. Copy both again from the "
                                         "Self Client's Client Secret tab.",
                "invalid_client": "Zoho doesn't know that Client ID. Copy it again from the Self Client's Client Secret "
                                  "tab (it must be a client made at api-console.zoho.in).",
                "invalid_code": "The grant code wasn't accepted. A code works once, even when the attempt failed, and "
                                "only for the minutes you chose. Generate a new one and paste it straight away.",
            }.get(e.code or "", e.message or "Zoho refused the sign-in.")
            print(f"\nZoho didn't accept that ({e.code or e.kind}). {why}")
            return 1
        refresh = body.get("refresh_token")
        if not isinstance(refresh, str) or not refresh:
            print("Zoho signed in but gave no refresh token. Make a new grant code and try again.")
            return 1
        api = Sprints(http, client_id, secret, refresh, per_minute=20)
        api._access, api._access_until = body["access_token"], api._clock() + expires_in(body)
        try:
            who = await find_identity(api, cfg.team_id)
        except ZohoError as e:
            print(f"Signed in, but Zoho Sprints refused the first read ({e.kind}{': ' + e.message if e.message else ''}).")
            print("Check that the grant code was made with the whole scope line above, for your Sprints workspace.")
            return 1
    if who.team_id is None:
        print("Signed in, but couldn't tell which Sprints workspace to use. Add  team_id = \"…\"  under [zoho] "
              "in the config file (the number in your Sprints address) and run this again.")
        return 1
    me = who.user
    if me is None and who.candidates:
        print(f"\nWorkspace: {who.team_name}. Zoho didn't say which member you are. Pick yourself:")
        for n, m in enumerate(who.candidates, 1):
            print(f"  {n:>2}. {m.name}{f'  <{m.email}>' if m.email else ''}")
        pick = input("Number: ").strip()
        if pick.isdigit() and 1 <= int(pick) <= len(who.candidates):
            me = who.candidates[int(pick) - 1]
    if me is None:
        print("Couldn't work out which workspace member you are, so nothing was saved.")
        return 1
    values = {"client_id": client_id, "client_secret": secret, "refresh_token": refresh,
              "team_id": who.team_id, "user_id": me.id}
    if me.zuid:
        values["zuid"] = me.zuid
    path = _save("zoho", values)
    print(f"\nConnected as {me.name} in {who.team_name}. Saved to {path}.")
    print("Check what the agent reads with:  deskpanel-agent zoho-check")
    print("Then restart the DeskPanel agent (or Remote Trackpad).")
    return 0


def zoho_check() -> int:
    return asyncio.run(_zoho_check())


async def _zoho_check() -> int:
    from .collectors.csap import CsapAuthError, fetch_attendance
    from .collectors.zoho import ZohoCollector, dur
    from .hub import Hub, now_ms
    from .storage import Store
    from .zoho_sprints import Sprints, ZohoError

    cfg = load_config()
    if not (cfg.csap.token or cfg.zoho.refresh_token):
        print("Nothing is connected yet. Run  deskpanel-agent zoho-login  and  deskpanel-agent csap-login.")
        return 1
    async with httpx.AsyncClient(headers={"User-Agent": "DeskPanel"}) as http:
        if cfg.csap.token:
            try:
                a = await fetch_attendance(http, cfg.csap.token, now_ms())
                at = "not checked in" if a.check_in is None else \
                    f"in at {dt.datetime.fromtimestamp(a.check_in / 1000):%H:%M}"
                print(f"CSAP attendance: {at}, {dur(a.worked_ms / 60000)} in the office, "
                      f"{'punched in' if a.is_in else 'punched out'}, {dur(a.break_ms / 60000)} of breaks.")
            except CsapAuthError:
                print("CSAP attendance: the sign-in expired. Run  deskpanel-agent csap-login  again.")
            except (httpx.HTTPError, ValueError) as e:
                print(f"CSAP attendance: couldn't read it ({type(e).__name__}).")
        else:
            print("CSAP attendance: not connected (deskpanel-agent csap-login).")

        z = cfg.zoho
        if not (z.client_id and z.client_secret and z.refresh_token and z.team_id and z.user_id):
            print("Zoho Sprints: not connected (deskpanel-agent zoho-login).")
            return 0
        print("Zoho Sprints: reading your projects. This takes a few minutes: Zoho allows 30 calls a minute.")
        scratch = tempfile.TemporaryDirectory()  # the check keeps nothing, not even the ticket cache
        c = ZohoCollector(Store(Path(scratch.name) / "check.db"), z, cfg.csap, http=http,
                          api=Sprints(http, z.client_id, z.client_secret, z.refresh_token, per_minute=20))
        c.hub = Hub()
        try:
            await c.sweep()
            await c.refresh_timer()
        except ZohoError as e:
            print(f"Zoho Sprints: a read failed ({e.kind}{' ' + e.code if e.code else ''}{': ' + e.message if e.message else ''}).")
            if e.kind == "auth":
                print("Run  deskpanel-agent zoho-login  again.")
            return 1
        finally:
            await c.stop()
            c.store.close()
            scratch.cleanup()
        d = json.loads(c.hub.latest["zoho"])["data"]
    tickets = d.get("tickets", [])
    for title, status in (("In progress", "progress"), ("To do", "todo")):
        rows = [t for t in tickets if t["status"] == status]
        print(f"\n{title} ({len(rows)})")
        for t in rows:
            today = f"  {dur(t['today_min'])} today" if t["today_min"] else ""
            print(f"  {t['key']:<7} {t['title'][:60]:<60}  {t.get('project') or ''}{today}")
    logged = sum(t["today_min"] for t in tickets) + d.get("other_today_min", 0)
    print(f"\nLogged today: {dur(logged)}.")
    tm = d.get("timer")
    if tm:
        on = next((t for t in tickets if t["id"] == tm["ticket_id"]), None)
        print(f"Timer: {'running' if tm['running'] else 'paused'} at {dur(tm['elapsed_ms'] / 60000)}"
              f"{' on ' + on['key'] + ' ' + on['title'][:50] if on else ''}.")
    else:
        print("Timer: none running or paused.")
    if not c.global_timers:
        print("(Zoho refused the list of your timers, so they are read ticket by ticket: a little slower.)")
    print(f"\n{c.api.calls} calls to Zoho. Nothing was changed.")
    return 0
