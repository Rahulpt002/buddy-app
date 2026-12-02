"""claude.ask: Claude Code permission prompts / questions answered from the phone (hook -> agent -> phone)."""
import asyncio
import io
import json
import sys

import pytest
from fastapi.testclient import TestClient

from deskpanel_agent import claude_hook
from deskpanel_agent.collectors.claude_ask import ClaudeAskCollector, decision_for, describe, questions_of
from deskpanel_agent.hub import ActionError, Client, Hub
from deskpanel_agent.pairing import Identity
from deskpanel_agent.server import create_web_app

Q = {"questions": [
    {"question": "Which layout?", "header": "Layout", "multiSelect": False,
     "options": [{"label": "Grid", "description": "tiles"}, {"label": "List", "description": "rows"}]},
    {"question": "Which extras?", "header": "Extras", "multiSelect": True,
     "options": [{"label": "Search", "description": ""}, {"label": "Sort", "description": ""}]},
]}


def test_describe_tools():
    assert describe("Bash", {"command": "flutter test", "description": "Run tests"}) == ("Run a command", "flutter test", "Run tests")
    assert describe("Edit", {"file_path": "/a/b.dart"})[1] == "/a/b.dart"
    assert describe("mcp__github__create_issue", {"title": "x"})[0] == "Use github"
    assert len(describe("Bash", {"command": "x" * 2000})[1]) == 600


def test_decisions():
    perm = {"kind": "permission"}
    assert decision_for(perm, {"allow": True}) == {"behavior": "allow"}
    assert decision_for(perm, {"allow": False})["behavior"] == "deny"
    q = {"kind": "question", "questions": questions_of(Q), "input": Q}
    d = decision_for(q, {"answers": {"Which layout?": ["List", "Grid"], "Which extras?": ["Search", "Sort", "Nope"]}})
    assert d["behavior"] == "allow"
    assert d["updatedInput"]["answers"] == {"Which layout?": "List", "Which extras?": "Search, Sort"}
    assert d["updatedInput"]["questions"] == Q["questions"]  # the whole input goes back, plus answers
    d = decision_for(q, {"other": {"Which layout?": "  A carousel "}})
    assert d["updatedInput"]["answers"] == {"Which layout?": "A carousel"}
    with pytest.raises(ActionError):
        decision_for(q, {"answers": {"Which layout?": ["Not an option"]}})


async def _setup(tmp_path, phone=True):
    hub = Hub()
    ask = ClaudeAskCollector(token_path=tmp_path / "hook_token")
    hub.add_provider(ask)
    await hub.start()
    if phone:
        c = Client(lambda s: asyncio.sleep(0))
        hub.add_client(c)
        hub.subscribe(c, ["claude.ask"])
    return hub, ask


def test_phone_answers_a_permission(tmp_path):
    async def go():
        hub, ask = await _setup(tmp_path)
        req = {"hook_event_name": "PermissionRequest", "session_id": "s1", "cwd": "/x/buddy app",
               "tool_name": "Bash", "tool_input": {"command": "rm -rf build"}}
        task = asyncio.create_task(ask.ask(req))
        await asyncio.sleep(0.05)
        item = json.loads(hub.latest["claude.ask"])["data"]["items"][0]
        assert item["summary"] == "rm -rf build" and item["project"] == "buddy app" and "input" not in item
        await ask.actions["claude.answer"]({"id": item["id"], "allow": False}, None)
        assert (await task)["behavior"] == "deny"
        assert json.loads(hub.latest["claude.ask"])["data"]["items"] == []
        with pytest.raises(ActionError, match="Already answered"):
            await ask.actions["claude.answer"]({"id": item["id"], "allow": True}, None)
        await hub.stop()
    asyncio.run(go())


def test_desk_answer_or_new_activity_clears_the_card(tmp_path):
    async def go():
        hub, ask = await _setup(tmp_path)
        req = {"hook_event_name": "PermissionRequest", "session_id": "s1", "tool_name": "Write", "tool_input": {}}
        dropped = asyncio.Event()

        async def gone():
            return dropped.is_set()
        task = asyncio.create_task(ask.ask(req, gone=gone))
        await asyncio.sleep(0.05)
        dropped.set()  # Claude Code cancelled the hook: answered at the desk
        assert await asyncio.wait_for(task, 2) is None
        assert not ask.items
        task = asyncio.create_task(ask.ask(req))
        await asyncio.sleep(0.05)
        assert ask.clear({"session_id": "s1"}) == 1
        assert await task is None
        await hub.stop()
    asyncio.run(go())


def test_no_phone_means_no_wait(tmp_path):
    async def go():
        hub, ask = await _setup(tmp_path, phone=False)
        r = await asyncio.wait_for(ask.ask({"hook_event_name": "PermissionRequest", "tool_name": "Bash"}), 1)
        assert r is None
        await hub.stop()
    asyncio.run(go())


def test_hook_routes_need_the_token(tmp_path):
    async def go():
        hub, ask = await _setup(tmp_path, phone=False)
        app = create_web_app(hub, Identity(agent_id="a", token="t" * 32, web_token="w" * 32), 8766)
        with TestClient(app, base_url="http://127.0.0.1:8766") as cl:
            assert cl.post("/hook/ask", json={}).status_code == 403
            assert cl.post("/hook/ask", json={}, headers={"X-DeskPanel-Hook": "nope"}).status_code == 403
            h = {"X-DeskPanel-Hook": ask.token}
            assert cl.post("/hook/ask", json={}, headers={**h, "Origin": "http://evil.test"}).status_code == 403
            assert cl.post("/hook/ask", json={"hook_event_name": "PermissionRequest"}, headers=h).json() == {}
            assert cl.post("/hook/clear", json={"session_id": "s"}, headers=h).json() == {}
        await hub.stop()
    asyncio.run(go())
    assert oct((tmp_path / "hook_token").stat().st_mode)[-3:] == "600"


def test_hook_script_prints_the_decision(monkeypatch, capsys):
    monkeypatch.setattr(claude_hook, "post", lambda path, payload, timeout: {"decision": {"behavior": "allow"}})
    monkeypatch.setattr(sys, "stdin", io.StringIO(json.dumps({"hook_event_name": "PermissionRequest"})))
    claude_hook.main()
    out = json.loads(capsys.readouterr().out)
    assert out == {"hookSpecificOutput": {"hookEventName": "PermissionRequest", "decision": {"behavior": "allow"}}}

    def boom(*a, **k):
        raise OSError("agent not running")
    monkeypatch.setattr(claude_hook, "post", boom)
    monkeypatch.setattr(sys, "stdin", io.StringIO(json.dumps({"hook_event_name": "PermissionRequest"})))
    assert claude_hook.main() == 0 and capsys.readouterr().out == ""  # silent: the normal prompt carries on
