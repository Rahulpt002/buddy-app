"""The desk pet's game layer: coin ledger, caps, shop, bond XP, offline catch-up, quests,
streak and laser rounds (game/*.py, collectors/pet.py)."""
import asyncio
import datetime as dt
from pathlib import Path

import pytest

from deskpanel_agent.collectors.pet import PetBrain, PetCollector
from deskpanel_agent.game.game import Game
from deskpanel_agent.game.ledger import Ledger
from deskpanel_agent.game.tuning import Tuning
from deskpanel_agent.hub import ActionError, Hub
from deskpanel_agent.storage import Store

T = Tuning()


class Clock:
    def __init__(self, when: dt.datetime):
        self.t = when.timestamp()

    def __call__(self):
        return self.t

    def plus(self, **kw):
        self.t += dt.timedelta(**kw).total_seconds()


def cat(when=dt.datetime(2026, 12, 1, 10, 0), watched=True, **kw):
    c = Clock(when)
    b = PetBrain(c, store=Store(Path(":memory:")), tuning=T)
    b.watched = watched
    for k, v in kw.items():
        setattr(b, k, v)
    return b, c


# ------------------------------------------------------------------ ledger

def test_same_source_pays_once():
    b, c = cat()
    g = b.game
    assert g.earn("commit", "abc123", "Commit") == 2
    assert g.earn("commit", "abc123", "Commit") == 0
    assert g.coins == 2
    assert len([e for e in g.events if e["type"] == "coins"]) == 1


def test_daily_caps_and_reset_next_day():
    b, c = cat()
    g = b.game
    paid = sum(g.earn("focus", f"s{i}", "Focus session") for i in range(12))
    assert paid == 8 * 10  # max 8 focus sessions a day
    assert sum(g.earn("commit", f"c{i}", "Commit") for i in range(30)) == 20 * 2
    assert g.earn("focus", "s3", "again") == 0  # a capped session can't pay later either
    c.plus(days=1)
    b.advance()
    assert g.earn("focus", "next-day", "Focus session") == 10


def test_ledger_rows_are_unique_and_balance_never_negative():
    s = Store(Path(":memory:"))
    L = Ledger(s)
    assert L.pay("mock", "x", 5, "2026-12-01", 0).amount == 5
    assert L.pay("mock", "x", 5, "2026-12-01", 0).status == "duplicate"
    assert L.spend("own:yarn", 60, "2026-12-01", 0) == 55  # 55 missing, nothing written
    assert L.balance() == 5 and L.owned() == set()


# ------------------------------------------------------------------ shop

def test_buying_with_too_few_coins_is_refused():
    b, _ = cat()
    g = b.game
    with pytest.raises(ActionError, match="Need 60 more coins"):
        g.buy("yarn")
    assert g.coins == 0 and "yarn" not in g.ledger.owned()
    with pytest.raises(ActionError, match="Need 15 more coins"):
        b.feed("tuna")
    assert b.bowl is None


def test_buying_wearing_and_placing():
    b, _ = cat()
    g = b.game
    g.pay("mock", "m1", 500, "Test coins")
    assert g.buy("collar") == 420
    with pytest.raises(ActionError, match="already have"):
        g.buy("collar")
    g.wear("collar")
    with pytest.raises(ActionError):
        g.wear("hat")  # not owned
    g.buy("bed")
    g.place({"surface": "phone", "item": "bed", "page": "home", "card": 2, "fx": 0.4})
    assert g.snapshot()["placements"]["phone"] == [{"item": "bed", "page": "home", "card": 2, "fx": 0.4}]
    with pytest.raises(ActionError):
        g.place({"surface": "phone", "item": "post", "page": "home", "card": 1, "fx": 0.5})  # not owned
    g.unplace({"surface": "phone", "item": "bed"})
    assert g.snapshot()["placements"]["phone"] == []


def test_paid_food_costs_coins_and_gives_more():
    b, _ = cat(hunger=80.0)
    g = b.game
    g.pay("mock", "m1", 100, "Test coins")
    bid = b.feed("chicken")
    assert g.coins == 75
    xp, fun = g.xp, b.fun
    b.ate(bowl=bid)
    assert g.xp - xp == T["food"]["chicken"]["xp"]
    assert b.fun > fun
    assert g.coins == 75 + 3  # first meal of the day


def test_first_feed_pays_once_a_day():
    b, c = cat()
    for _ in range(3):
        b.ate(bowl=b.feed())
    assert b.game.coins == 3


# ------------------------------------------------------------------ bond

def test_bond_never_goes_down_and_levels_announce_once():
    b, _ = cat()
    g = b.game
    xp = g.xp
    for kind in ("hiss", "overstim", "picked", "landed"):
        b.event(kind, {})
    assert g.xp == xp
    g.set_level(1)  # test tools may; nothing else does
    for _ in range(25):
        b.event("stroke", {})
    assert g.level == 2  # 20 XP from petting (capped at 25 a day)
    assert [e["level"] for e in g.events if e["type"] == "level"] == [2]


def test_old_bond_becomes_xp_at_the_same_level():
    lv = T.levels
    for bond, level in ((0, 1), (46, 5), (66, 7), (99, 10)):
        assert Game(PetBrain(Clock(dt.datetime(2026, 12, 1)), tuning=T), Ledger(Store(Path(":memory:"))), T).xp_from_bond(bond, lv) >= lv[level - 1]


def test_gifts_follow_unlocks():
    b, c = cat()
    g = b.game
    g.set_level(3)
    assert g.gift_ready() is None
    g.set_level(4)
    assert g.gift_ready() == "daily"
    assert 1 <= g.claim_gift() <= 5
    assert g.gift_ready() is None
    with pytest.raises(ActionError):
        g.claim_gift()
    g.set_level(9)
    assert g.gift_ready() == "golden" and g.claim_gift() == 25
    c.plus(days=1)
    b.advance()
    assert g.gift_ready() == "daily"  # golden is weekly


# ------------------------------------------------------------------ away catch-up

def test_nobody_watching_stops_at_hungry():
    b, c = cat(watched=False, hunger=40.0)
    for _ in range(10 * 60):  # 10 hours, one tick a minute
        c.plus(minutes=1)
        b.advance()
    assert b.hunger <= T["needs"]["away_hunger_cap"]
    assert b.mood == "hungry"


def test_agent_off_overnight_stops_at_hungry():
    b, c = cat(hunger=60.0)
    c.plus(hours=10)
    b.advance()
    assert b.hunger <= T["needs"]["away_hunger_cap"] and b.mood != "angry"


def test_watched_cat_can_still_sulk_when_starving():
    b, c = cat(hunger=60.0)
    for _ in range(6 * 60):
        c.plus(minutes=1)
        b.advance()
    assert b.mood == "angry"  # the worst outcome: sulking


# ------------------------------------------------------------------ quests

def test_quests_reset_at_local_midnight():
    b, c = cat(when=dt.datetime(2026, 12, 1, 23, 58))
    g = b.game
    first = [q["id"] for q in g.quests()]
    kinds = {x["id"]: x["kind"] for x in T["quests"]["pool"]}
    assert len(first) == 3 and len({kinds[q] for q in first}) == 3  # three different kinds
    for _ in range(10):
        b.event("stroke", {})
    before = {q["id"]: q["progress"] for q in g.quests()}
    c.plus(minutes=3)  # 00:01
    b.advance()
    assert g.day == "2026-12-02"
    assert all(q["progress"] == 0 for q in g.quests())
    assert g.snapshot()["quests"]["resets_at"] == int(dt.datetime(2026, 12, 3).timestamp() * 1000)
    assert before  # (yesterday's progress is gone, not carried over)


def test_quests_pay_once_and_bonus_once():
    b, c = cat()
    g = b.game
    g.counts.update(feed=9, treat=9, pet=99, play=999, focus=9, laser=99)
    g.count("pet", 1)
    quest_coins = sum(e["coins"] for e in g.events if e["type"] == "quest")
    assert quest_coins == 3 * 10 + 15
    g.count("pet", 1)
    assert sum(e["coins"] for e in g.events if e["type"] == "quest") == quest_coins


# ------------------------------------------------------------------ streak

def _care_day(b):
    b.ate(bowl=b.feed())
    b.event("play", {"fun": 5, "secs": 30})


def test_streak_counts_resets_and_rewards_once():
    b, c = cat()
    g = b.game
    for _ in range(7):
        _care_day(b)
        c.plus(days=1)
        b.advance()
    assert g.streak["days"] == 7
    streak_coins = [e["coins"] for e in g.events if e["type"] == "streak"]
    assert streak_coins == [30]
    c.plus(days=1)  # skipped a whole day
    b.advance()
    assert g.streak_view()["days"] == 0
    _care_day(b)
    assert g.streak["days"] == 1
    assert g.coins >= 30  # nothing taken away


def test_only_feeding_or_only_playing_is_not_a_care_day():
    b, c = cat()
    b.ate(bowl=b.feed())
    assert b.game.streak["days"] == 0
    b.event("play", {"secs": 10})
    assert b.game.streak["days"] == 1


# ------------------------------------------------------------------ laser chase

def test_laser_rounds_pay_three_times_a_day_max_ten():
    b, c = cat(energy=100.0)
    g = b.game
    paid = []
    for _ in range(5):
        b.energy = 100.0
        r = g.game_start("laser")
        c.plus(seconds=30)
        paid.append(g.game_finish("laser", r["round"], 999)["coins"])
    assert paid == [10, 10, 10, 0, 0]
    assert g.laser["best"] == T["laser"]["max_score"]


def test_laser_round_cant_pay_twice_or_start_when_blocked():
    b, c = cat(energy=100.0)
    g = b.game
    r = g.game_start("laser")
    assert g.game_finish("laser", r["round"], 9)["coins"] == 4
    with pytest.raises(ActionError):
        g.game_finish("laser", r["round"], 9)
    b.energy = 10.0
    assert g.game_block() == "tired"
    with pytest.raises(ActionError):
        g.game_start("laser")
    b.asleep = True
    assert g.game_block() == "asleep"


# ------------------------------------------------------------------ collector / mock tools

def test_mock_tools_and_actions(tmp_path):
    async def go():
        hub = Hub()
        c = Clock(dt.datetime(2026, 12, 1, 12))
        p = PetCollector(Store(tmp_path / "db"), clock=c, debug=True, tuning=T)
        hub.add_provider(p)
        await hub.start()
        await p.actions["pet.debug"]({"op": "focus"}, None)
        await p.actions["pet.debug"]({"op": "commit"}, None)
        await p.actions["pet.debug"]({"op": "print"}, None)
        await p.actions["pet.debug"]({"op": "coins", "n": 100}, None)
        assert p.brain.game.coins == 10 + 2 + 15 + 100
        await p.actions["pet.debug"]({"op": "level", "n": 6}, None)
        assert '"level":6' in hub.latest["pet"] and '"debug":true' in hub.latest["pet"]
        r = await p.actions["pet.debug"]({"op": "day"}, None)
        assert r["day"] == "2026-12-02"
        assert (await p.actions["pet.earn"]({"kind": "focus", "id": "phone:1"}, None)) == {"paid": 10}
        assert (await p.actions["pet.earn"]({"kind": "focus", "id": "phone:1"}, None)) == {"paid": 0}
        with pytest.raises(ActionError):
            await p.actions["pet.earn"]({"kind": "commit", "id": "x"}, None)  # screens can't claim commits
        await hub.stop()
    asyncio.run(go())


def test_debug_tools_are_off_outside_mock(tmp_path):
    p = PetCollector(Store(tmp_path / "db"), tuning=T)
    assert "pet.debug" not in p.actions


def test_state_and_coins_survive_a_restart(tmp_path):
    c = Clock(dt.datetime(2026, 12, 1, 12))
    p = PetCollector(Store(tmp_path / "db"), clock=c, tuning=T)
    p.brain.game.pay("mock", "m", 200, "Test coins")
    p.brain.game.buy("hat")
    p.brain.game.wear("hat")
    p.brain.game.add_xp(100)
    p.save()
    q = PetCollector(Store(tmp_path / "db"), clock=c, tuning=T)
    assert q.brain.game.coins == 60 and q.brain.game.wearing == "hat" and q.brain.game.xp == p.brain.game.xp


# ------------------------------------------------------------------ earning hooks

def test_commit_query_and_parsing():
    from deskpanel_agent.collectors.github import commits_query, parse_commits, parse_repos_today
    q, v = commits_query(["me/app", 'evil/x") { viewer { login } } #'])
    assert '"' not in q and v["o1"] == "evil" and v["n0"] == "app"  # names only as variables
    assert parse_repos_today({"data": {"viewer": {"id": "U1", "contributionsCollection": {
        "commitContributionsByRepository": [{"repository": {"nameWithOwner": "me/app"}}]}}}}) == ("U1", ["me/app"])
    body = {"data": {"r0": {"nameWithOwner": "me/app", "defaultBranchRef": {"target": {"history": {
        "nodes": [{"oid": "a1"}, {"oid": "b2"}]}}}}, "r1": None}}
    assert parse_commits(body) == [("a1", "me/app"), ("b2", "me/app")]


def test_github_pays_each_commit_once():
    from deskpanel_agent.collectors.github import GithubCollector
    from deskpanel_agent.config import GithubCfg

    b, _ = cat()
    answers = [
        {"data": {"viewer": {"id": "U1", "contributionsCollection": {"commitContributionsByRepository": [
            {"repository": {"nameWithOwner": "me/app"}}]}}}},
        {"data": {"r0": {"nameWithOwner": "me/app", "defaultBranchRef": {"target": {"history": {
            "nodes": [{"oid": "a1"}, {"oid": "b2"}]}}}}}},
    ]

    class G(GithubCollector):
        calls = -1

        async def _post(self, query, variables):
            self.calls += 1
            return answers[self.calls % 2]

    g = G(Store(Path(":memory:")), GithubCfg(token="x"), earn=b.game.earn)
    assert asyncio.run(g.pay_commits()) == 4
    assert asyncio.run(g.pay_commits()) == 0  # same SHAs: nothing twice


def test_print_finished_fires_once_per_job():
    from types import SimpleNamespace

    from deskpanel_agent.collectors.printer.collector import PrinterCollector

    seen = []
    pc = PrinterCollector.__new__(PrinterCollector)
    pc.on_finished, pc._was_printing = (lambda job, name: seen.append((job, name))), False
    pc.backend = SimpleNamespace(state={"task_id": "77", "subtask_id": "88", "subtask_name": "Benchy"})
    for st in ("finished", "printing", "printing", "finished", "finished", "idle"):
        pc._check_finished(SimpleNamespace(state=st))
    assert seen == [("77:88", "Benchy")]  # not the job that was already finished at start


# ------------------------------------------------------------------ the bigger shop

def test_catalog_has_a_dozen_per_group_with_uses_and_slots():
    c = T.catalog()
    assert {g: len(v) for g, v in c.items()} == {"food": 12, "toys": 12, "furniture": 12, "accessories": 12}
    assert {i["use"] for i in c["toys"]} == {"roll", "pounce", "hide"}
    assert {i["use"] for i in c["furniture"]} == {"nap", "scratch", "sit", "climb"}
    assert {i["slot"] for i in c["accessories"]} == {"head", "neck", "face"}
    assert all("fun" in i and "xp" in i for i in c["food"])
    ids = [i["id"] for g in c.values() for i in g]
    assert len(ids) == len(set(ids))  # one id space: an id means one thing


def test_new_items_buy_wear_place_and_feed():
    b, _ = cat(hunger=80.0)
    g = b.game
    g.pay("mock", "m", 5000, "Test coins")
    for item in ("crown", "tunnel", "tree", "aquarium", "sunglasses"):
        g.buy(item)
    g.wear("crown")
    g.wear("sunglasses")
    assert g.wearing == "sunglasses"
    g.place({"surface": "phone", "item": "tree", "page": "home", "card": 3, "fx": 0.2})
    g.place({"surface": "phone", "item": "aquarium", "page": "home", "card": 3, "fx": 0.8})
    assert len(g.snapshot()["placements"]["phone"]) == 2  # several pieces per page
    with pytest.raises(ActionError):
        g.place({"surface": "phone", "item": "tunnel", "page": "home", "card": 1, "fx": 0.5})  # a toy isn't furniture
    with pytest.raises(ActionError):
        g.wear("tunnel")
    xp = g.xp
    b.ate(bowl=b.feed("sushi"))
    assert g.xp - xp == T["food"]["sushi"]["xp"] and b.diary[0]["text"] == "Ate a bowl of sushi feast"


def test_tuning_rejects_unknown_uses(tmp_path):
    bad = tmp_path / "t.toml"
    bad.write_text(T.path.read_text().replace('use = "hide" }', 'use = "juggle" }', 1))
    with pytest.raises(ValueError, match="toys"):
        Tuning(bad)
