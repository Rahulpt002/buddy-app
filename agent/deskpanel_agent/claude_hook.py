"""Claude Code hook: send permission prompts and questions to the DeskPanel phone.

Registered in ~/.claude/settings.json for PermissionRequest (all tools, timeout 120 s) and, to clear
stale cards, PostToolUse / Stop / UserPromptSubmit (async). Reads the hook's JSON from stdin, posts it
to the agent's local desk server (127.0.0.1 only, its own secret token in ~/.deskpanel/hook_token),
and for PermissionRequest prints the phone's decision. Anything going wrong (agent not running, no
phone connected, no answer in time) prints nothing, so the normal prompt simply carries on.

Standard library only: Claude Code runs it with `python -I`.
"""
import json
import os
import sys
import tomllib
import urllib.request
from pathlib import Path


def home() -> Path:
    return Path(os.environ.get("DESKPANEL_HOME") or Path.home() / ".deskpanel")


def port() -> int:
    try:
        cfg = tomllib.loads((home() / "config.toml").read_text())
        return int(cfg.get("server", {}).get("web_port", 8766))
    except Exception:  # noqa: BLE001
        return 8766


def post(path: str, payload: dict, timeout: float) -> dict:
    token = (home() / "hook_token").read_text().strip()
    req = urllib.request.Request(
        f"http://127.0.0.1:{port()}{path}", data=json.dumps(payload).encode(), method="POST",
        headers={"Content-Type": "application/json", "X-DeskPanel-Hook": token})
    with urllib.request.urlopen(req, timeout=timeout) as r:  # noqa: S310 - fixed local URL
        return json.loads(r.read() or b"{}")


def main() -> int:
    try:
        payload = json.load(sys.stdin)
    except ValueError:
        return 0
    event = payload.get("hook_event_name")
    try:
        if event == "PermissionRequest":
            out = post("/hook/ask", payload, timeout=115)
            decision = out.get("decision")
            if isinstance(decision, dict) and decision.get("behavior") in ("allow", "deny"):
                print(json.dumps({"hookSpecificOutput": {"hookEventName": "PermissionRequest", "decision": decision}}))
        elif event in ("PostToolUse", "Stop", "UserPromptSubmit"):
            post("/hook/clear", {"session_id": payload.get("session_id"), "event": event}, timeout=3)
    except Exception:  # noqa: BLE001 - never get in Claude Code's way
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
