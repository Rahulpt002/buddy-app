"""`claude.ask`: Claude Code's permission prompts and questions, answerable from the phone.

A Claude Code hook (deskpanel_agent/claude_hook.py, registered in ~/.claude/settings.json) posts each
PermissionRequest to the agent's local desk server (127.0.0.1 only, with its own secret token). The
agent shows it on the phone and holds the hook's request open until:
- the phone answers (`claude.answer`) -> the hook returns that decision to Claude Code;
- the desk answers first -> Claude Code cancels the hook, its connection drops, the card goes;
- or ~110 s pass, or no phone is connected -> no decision, the normal prompt carries on.
Other hook events (PostToolUse, Stop, UserPromptSubmit) clear that session's cards.

AskUserQuestion is answered the documented way: allow + updatedInput {questions, answers}, where
answers maps each question's text to the chosen label(s) (several joined with ", ").
"""
from __future__ import annotations

import asyncio
import hmac
import logging
import os
import secrets
import time
import uuid
from pathlib import Path
from typing import Any

from ..config import home_dir
from ..hub import ActionError, Progress
from .base import BaseProvider

log = logging.getLogger(__name__)

WAIT_S = 110.0          # a little under the hook's own timeout (120 s in settings)
MAX_ITEMS = 12
TOKEN_FILE = "hook_token"

TITLES = {
    "Bash": "Run a command", "Edit": "Edit a file", "MultiEdit": "Edit a file", "Write": "Write a file",
    "NotebookEdit": "Edit a notebook", "WebFetch": "Open a web page", "WebSearch": "Search the web",
    "Read": "Read a file", "Agent": "Start a helper", "Task": "Start a helper", "Skill": "Use a skill",
}


def _clip(s: Any, n: int) -> str:
    s = str(s or "")
    return s if len(s) <= n else s[: n - 1] + "…"


def describe(tool: str, inp: dict) -> tuple[str, str, str]:
    """(title, summary, detail) for a tool call, as the phone shows it."""
    inp = inp if isinstance(inp, dict) else {}
    title = TITLES.get(tool, f"Use {tool}")
    if tool == "Bash":
        return title, _clip(inp.get("command"), 600), _clip(inp.get("description"), 160)
    if tool in ("Edit", "MultiEdit", "Write", "Read", "NotebookEdit"):
        p = inp.get("file_path") or inp.get("notebook_path") or ""
        return title, _clip(p, 300), ""
    if tool == "WebFetch":
        return title, _clip(inp.get("url"), 300), _clip(inp.get("prompt"), 160)
    if tool == "WebSearch":
        return title, _clip(inp.get("query"), 300), ""
    if tool.startswith("mcp__"):
        parts = tool.split("__")
        return f"Use {parts[1] if len(parts) > 1 else 'a tool'}", _clip(parts[-1], 80), _clip(
            ", ".join(f"{k}: {v}" for k, v in list(inp.items())[:3]), 200)
    first = next(iter(inp.values()), "") if inp else ""
    return title, _clip(first, 300), ""


def questions_of(inp: dict) -> list[dict]:
    out = []
    for q in (inp or {}).get("questions") or []:
        if not isinstance(q, dict) or not isinstance(q.get("question"), str):
            continue
        out.append({
            "question": q["question"], "header": _clip(q.get("header"), 24), "multiSelect": bool(q.get("multiSelect")),
            "options": [{"label": str(o.get("label", "")), "description": _clip(o.get("description"), 200)}
                        for o in q.get("options") or [] if isinstance(o, dict) and o.get("label")],
        })
    return out


def decision_for(item: dict, answer: dict) -> dict:
    """The PermissionRequest hook output for the phone's answer."""
    if item["kind"] == "question":
        answers: dict[str, str] = {}
        picked = answer.get("answers") or {}
        other = answer.get("other") or {}
        for q in item["questions"]:
            text = q["question"]
            labels = [str(x) for x in (picked.get(text) or []) if isinstance(x, (str, int, float))]
            valid = {o["label"] for o in q["options"]}
            labels = [x for x in labels if x in valid]
            if isinstance(other.get(text), str) and other[text].strip():
                labels.append(other[text].strip()[:500])
            if labels:
                answers[text] = ", ".join(labels if q["multiSelect"] else labels[:1])
        if not answers:
            raise ActionError("bad_request", "Pick an option first")
        return {"behavior": "allow", "updatedInput": {**item["input"], "answers": answers}}
    if answer.get("allow"):
        return {"behavior": "allow"}
    return {"behavior": "deny", "message": "Denied from the DeskPanel phone."}


class ClaudeAskCollector(BaseProvider):
    topics = ("claude.ask",)

    def __init__(self, token_path: Path | None = None) -> None:
        super().__init__()
        self.token_path = token_path or home_dir() / TOKEN_FILE
        self.token = self._token()
        self.items: dict[str, dict] = {}
        self.waiters: dict[str, asyncio.Future] = {}
        self.actions = {"claude.answer": self._answer}

    def _token(self) -> str:
        """The hook's secret: created once, readable only by you (0600)."""
        p = self.token_path
        try:
            t = p.read_text().strip()
            if len(t) >= 32:
                return t
        except OSError:
            pass
        p.parent.mkdir(parents=True, exist_ok=True)
        t = secrets.token_urlsafe(32)
        fd = os.open(p, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w") as f:
            f.write(t)
        return t

    def check(self, token: str | None) -> bool:
        return bool(token) and hmac.compare_digest(token, self.token)

    async def start(self, hub) -> None:  # noqa: ANN001
        await super().start(hub)
        hub.claude_ask = self  # the desk server's /hook routes find it here

    async def setup(self) -> None:
        self.push()

    def loops(self) -> list[str]:
        return ["expire"]

    async def expire(self) -> None:
        while True:
            await asyncio.sleep(2)
            now = time.time() * 1000
            gone = [k for k, v in self.items.items() if v["expires_at"] < now]
            for k in gone:
                self._drop(k)
            if gone:
                self.push()

    def push(self) -> None:
        items = sorted(self.items.values(), key=lambda v: v["created_at"])
        self.publish("claude.ask", {"status": "ok", "items": [{k: v for k, v in i.items() if k != "input"} for i in items]})

    def _drop(self, item_id: str, result: dict | None = None) -> None:
        self.items.pop(item_id, None)
        f = self.waiters.pop(item_id, None)
        if f and not f.done():
            f.set_result(result)

    # ------------------------------------------------------------ from the hook

    def phone_connected(self) -> bool:
        assert self.hub
        return self.hub.subscribers("claude.ask") > 0

    async def ask(self, payload: dict, gone: Any = None) -> dict | None:
        """Hold a PermissionRequest until the phone answers. Returns the hook's decision or None.
        `gone()` (awaitable) tells whether the hook's connection dropped (the desk answered)."""
        if payload.get("hook_event_name") != "PermissionRequest" or not self.phone_connected():
            return None
        tool = str(payload.get("tool_name") or "")
        inp = payload.get("tool_input") if isinstance(payload.get("tool_input"), dict) else {}
        now = time.time() * 1000
        item_id = uuid.uuid4().hex[:10]
        item: dict = {
            "id": item_id, "session": str(payload.get("session_id") or "")[:64],
            "project": Path(str(payload.get("cwd") or "")).name[:60], "tool": tool,
            "created_at": int(now), "expires_at": int(now + WAIT_S * 1000), "input": inp,
        }
        if tool == "AskUserQuestion" and questions_of(inp):
            item.update(kind="question", title="Claude has a question", questions=questions_of(inp))
        else:
            title, summary, detail = describe(tool, inp)
            item.update(kind="permission", title=title, summary=summary, detail=detail)
        if len(self.items) >= MAX_ITEMS:
            self._drop(min(self.items.values(), key=lambda v: v["created_at"])["id"])
        loop = asyncio.get_running_loop()
        fut: asyncio.Future = loop.create_future()
        self.items[item_id] = item
        self.waiters[item_id] = fut
        self.push()
        try:
            deadline = loop.time() + WAIT_S
            while not fut.done():
                left = deadline - loop.time()
                if left <= 0:
                    break
                try:
                    await asyncio.wait_for(asyncio.shield(fut), min(0.5, left))
                except asyncio.TimeoutError:
                    if gone is not None and await gone():
                        break  # answered at the desk: Claude Code cancelled the hook
            return fut.result() if fut.done() else None
        finally:
            if item_id in self.items:
                self._drop(item_id)
                self.push()

    def clear(self, payload: dict) -> int:
        """PostToolUse / Stop / UserPromptSubmit: that session moved on, so its cards are stale."""
        session = str(payload.get("session_id") or "")
        stale = [k for k, v in self.items.items() if v["session"] == session]
        for k in stale:
            self._drop(k)
        if stale:
            self.push()
        return len(stale)

    # ------------------------------------------------------------ from the phone

    async def _answer(self, p: dict, progress: Progress) -> dict:
        item = self.items.get(str(p.get("id") or ""))
        if item is None:
            raise ActionError("bad_request", "Already answered")
        decision = decision_for(item, p)
        self._drop(item["id"], decision)
        self.push()
        return {}
