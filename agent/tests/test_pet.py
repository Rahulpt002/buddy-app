"""The desk cat's needs, moods and shared food (collectors/pet.py)."""
import asyncio

import pytest

from deskpanel_agent.collectors.pet import PetBrain, PetCollector, clean_name
from deskpanel_agent.game.tuning import Tuning
from deskpanel_agent.hub import ActionError, Hub
from deskpanel_agent.protocol import PetData
from deskpanel_agent.storage import Store


class Clock:
    def __init__(self, t=1_000_000.0):
        self.t = t

    def __call__(self):
        return self.t


T = Tuning()
HUNGER_AWAKE = T["needs"]["hunger_awake"]
GAP_MAX_S = T["needs"]["gap_max_h"] * 3600


def brain(**kw):
    c = Clock()
    b = PetBrain(c)
    b.watched = True
    for k, v in kw.items():
        setattr(b, k, v)
    b.mood = b.compute_mood(c.t)
    return b, c


def test_new_cat_moves_in_content():
    b, _ = brain()
    assert b.mood == "content"
    assert b.diary[0]["text"] == "Moved in"
    PetData.model_validate(b.snapshot().model_dump())


def test_needs_run_in_real_time():
    b, c = brain()
    for _ in range(60):  # one minute in 1 s steps
        c.t += 1
        b.advance()
    assert b.hunger == pytest.approx(26 + 60 * HUNGER_AWAKE, abs=1e-6)
    # about 2.7 hours from fed to hungry, not minutes
    b.hunger = 3
    for _ in range(int(2.6 * 3600 / 30)):
        c.t += 30
        b.advance()
    assert b.mood != "hungry"
    for _ in range(int(0.3 * 3600 / 30)):
        c.t += 30
        b.advance()
    assert b.hunger > 70 and b.mood == "hungry" and b.beg_since


def test_gap_counts_as_a_nap_and_is_capped():
    b, c = brain(energy=30.0)
    xp = b.game.xp
    c.t += 3 * 24 * 3600  # agent off for 3 days
    b.advance()
    assert b.game.xp == xp  # bond never drops
    assert b.energy == 100.0
    assert b.hunger <= 26 + GAP_MAX_S * 0.0024


def test_moods_follow_needs():
    assert brain(annoy=60.0)[0].mood == "angry"
    assert brain(hunger=98.0)[0].mood == "angry"
    assert brain(hunger=80.0)[0].mood == "hungry"
    assert brain(energy=10.0)[0].mood == "sleepy"
    assert brain(fun=40.0, energy=90.0)[0].mood == "playful"
    b, c = brain(fun=10.0)
    assert b.mood != "sad"  # just touched
    b.last_touch = c.t - 21 * 60
    assert b.compute_mood(c.t) == "sad"


def test_bowl_is_shared_and_eaten_once():
    b, c = brain(hunger=85.0)
    bid = b.feed()
    assert b.feed() == bid  # one bowl at a time
    assert b.snapshot().bowl.id == bid
    assert b.ate(bowl=bid) is True
    assert b.ate(bowl=bid) is False  # the other screen's cat was too late
    assert b.hunger == 3 and b.bowl is None
    assert b.diary[0]["text"] == "Ate a full bowl"


def test_uneaten_food_is_eaten_eventually():
    b, c = brain(hunger=50.0)
    b.feed()
    b.treat()
    c.t += 121
    b.advance()
    assert b.bowl is None and b.treats == []


def test_treat_limit():
    b, _ = brain()
    for _ in range(5):
        b.treat()
    with pytest.raises(ActionError):
        b.treat()


def test_events():
    b, c = brain()
    xp = b.game.xp
    b.event("stroke", {"first": True})
    assert b.game.xp > xp and b.mood == "happy" and b.diary[0]["text"] == "Got some pets"
    b.event("overstim", {})
    assert b.mood == "angry"
    b.event("sleep", {"warm": True})
    assert b.asleep and b.mood == "sleepy"
    b.event("woken", {"gentle": False})
    assert not b.asleep
    b.event("play", {"fun": 999})
    with pytest.raises(ActionError):
        b.event("play", {"fun": "lots"})
    with pytest.raises(ActionError):
        b.event("explode", {})


def test_nap_recovers_energy_then_wakes():
    b, c = brain(energy=12.0)
    b.event("sleep", {})
    for _ in range(40):
        c.t += 30
        b.advance()
    assert b.energy == 100.0 and not b.asleep


def test_try_a_mood():
    for m in ("happy", "playful", "hungry", "sleepy", "sad", "angry"):
        b, _ = brain()
        b.set_mood(m)
        assert b.mood == m, m
    with pytest.raises(ActionError):
        brain()[0].set_mood("zen")


def test_settings_and_name():
    b, _ = brain()
    b.update_settings({"name": "  Sir\x00 Fluff\nington the Third ", "size": "l", "show": False, "bogus": 1})
    assert b.name == "Sir Fluffingto" and b.settings.size == "l" and b.settings.show is False
    with pytest.raises(ActionError):
        b.update_settings({"size": "xxl"})
    assert clean_name(None) == ""


def test_saved_state_survives_a_restart(tmp_path):
    c = Clock()
    store = Store(tmp_path / "db")
    p = PetCollector(store, clock=c)
    p.brain.update_settings({"name": "Tofu"})
    p.brain.feed()
    p.save()
    p2 = PetCollector(Store(tmp_path / "db"), clock=c)
    assert p2.brain.name == "Tofu" and p2.brain.bowl is not None
    assert p2.brain.diary == p.brain.diary


def test_collector_actions_publish(tmp_path):
    async def go():
        hub = Hub()
        c = Clock()
        p = PetCollector(Store(tmp_path / "db"), clock=c)
        hub.add_provider(p)
        await hub.start()
        res = await p.actions["pet.feed"]({}, None)
        assert "bowl" in res
        assert '"bowl":{"id"' in hub.latest["pet"]
        assert (await p.actions["pet.ate"]({"bowl": res["bowl"]}, None)) == {"applied": True}
        await p.actions["pet.settings"]({"name": "Miso"}, None)
        assert '"name":"Miso"' in hub.latest["pet"]
        with pytest.raises(ActionError):
            await p.actions["pet.ate"]({}, None)
        await hub.stop()
    asyncio.run(go())
