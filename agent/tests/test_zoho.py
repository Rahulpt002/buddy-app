"""The `zoho` topic in --mock: a timer that starts, pauses, switches tickets and logs its time."""
import json

import pytest

from deskpanel_agent import mock
from deskpanel_agent.collectors.zoho import ZohoCollector
from deskpanel_agent.hub import ActionError, Hub
from deskpanel_agent.mock import MockProvider
from deskpanel_agent.protocol import ZohoData


async def _noop(_data):
    pass


def _zoho(hub: Hub) -> ZohoData:
    return ZohoData.model_validate(json.loads(hub.latest["zoho"])["data"])


@pytest.fixture
def clock(monkeypatch):
    t = {"ms": 1_800_000_000_000}
    monkeypatch.setattr(mock, "now_ms", lambda: t["ms"])
    return t


@pytest.fixture
def p(clock):
    hub, prov = Hub(), MockProvider()
    prov.hub = hub
    prov._pub_zoho()
    return prov


def test_mock_starts_mid_afternoon_with_a_timer_running(p):
    z = _zoho(p.hub)
    assert z.timer and z.timer.ticket_id == "4821" and z.timer.running
    assert z.timer.elapsed_ms == (42 * 60 + 17) * 1000
    assert [t.status for t in z.tickets].count("progress") == 3
    assert sum(t.today_min for t in z.tickets) == 208
    assert z.check_in == z.timer.at - 323 * 60_000


async def test_pause_keeps_the_time_and_resume_counts_on(p, clock):
    clock["ms"] += 60_000
    assert (await p._zoho_toggle({}, _noop))["message"] == "Timer paused"
    z = _zoho(p.hub)
    assert not z.timer.running and z.timer.elapsed_ms == (43 * 60 + 17) * 1000
    clock["ms"] += 600_000  # paused: nothing counts
    assert (await p._zoho_toggle({}, _noop))["message"] == "Timer resumed"
    z = _zoho(p.hub)
    assert z.timer.running and z.timer.elapsed_ms == (43 * 60 + 17) * 1000 and z.timer.at == clock["ms"]


async def test_starting_another_ticket_logs_the_running_one(p):
    r = await p._zoho_start({"id": "4835"}, _noop)
    assert r["message"] == "Logged 42m to #4821. Timer started on #4835"
    z = _zoho(p.hub)
    by = {t.id: t for t in z.tickets}
    assert (by["4821"].today_min, by["4821"].logged_min) == (83 + 42, 205 + 42)
    assert by["4835"].status == "progress"
    assert z.timer.ticket_id == "4835" and z.timer.elapsed_ms == 0
    assert z.blocks[-1].ticket_id == "4821" and z.blocks[-1].end - z.blocks[-1].start == 42 * 60_000


async def test_play_on_the_running_ticket_pauses_it(p):
    assert (await p._zoho_start({"id": "4821"}, _noop))["message"] == "Timer paused"
    assert not _zoho(p.hub).timer.running


async def test_stop_logs_and_clears_the_timer(p):
    assert (await p._zoho_stop({}, _noop))["message"] == "Logged 42m to #4821"
    assert _zoho(p.hub).timer is None
    with pytest.raises(ActionError):
        await p._zoho_stop({}, _noop)
    with pytest.raises(ActionError):
        await p._zoho_toggle({}, _noop)
    assert (await p._zoho_start({"id": "4812"}, _noop))["message"] == "Timer started on #4812"


async def test_unknown_ticket_is_refused(p):
    with pytest.raises(ActionError) as e:
        await p._zoho_start({"id": "nope"}, _noop)
    assert e.value.code == "bad_request"


async def test_real_agent_says_zoho_is_not_connected(tmp_path):
    from deskpanel_agent.config import CsapCfg, ZohoCfg
    from deskpanel_agent.storage import Store

    hub = Hub()
    c = ZohoCollector(Store(tmp_path / "t.db"), ZohoCfg(), CsapCfg())
    hub.add_provider(c)
    await hub.start()
    data = json.loads(hub.latest["zoho"])["data"]
    assert data["status"] == "unconfigured" and "zoho-login" in data["message"] and "csap-login" in data["message"]
    await hub.stop()


async def test_mock_ticket_details_status_and_sync(p):
    d = await p._zoho_ticket({"id": "4835"}, _noop)
    assert d["status_id"] == "s1" and [x["name"] for x in d["statuses"]] == ["To do", "In progress", "QA Review", "Done"]
    assert "Steps to reproduce" in d["description"]
    assert (await p._zoho_status({"id": "4835", "status_id": "s2"}, _noop)) == {"message": "#4835 moved to In progress", "gone": False}
    assert next(t for t in _zoho(p.hub).tickets if t.id == "4835").status_name == "In progress"
    with pytest.raises(ActionError):  # the timer is on #4821
        await p._zoho_status({"id": "4821", "status_id": "s4"}, _noop)
    assert (await p._zoho_status({"id": "4835", "status_id": "s4"}, _noop))["gone"] is True
    assert all(t.id != "4835" for t in _zoho(p.hub).tickets)
    assert (await p._zoho_open({"id": "4821"}, _noop))["message"] == "Opened #4821 on the laptop"
    assert (await p._zoho_sync({}, _noop))["message"] == "Syncing with Zoho"
    assert (await p._zoho_sync({}, _noop))["message"] == "Already syncing"
    p._zoho_sync_task.cancel()
