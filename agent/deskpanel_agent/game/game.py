"""Coins, shop, bond XP and unlocks, daily quests, the care streak, gifts and mini-game rounds.

The needs side of the cat (hunger, energy, fun, moods) is in collectors/pet.py; this is the game
layer on top. All state is a plain dict saved with the cat (agent SQLite `kv`), plus the coin
ledger and furniture placements (their own tables, see ledger.py). Nothing here takes coins
away or lowers bond XP.
"""
from __future__ import annotations

import datetime as dt
import math
import random
import uuid
from typing import TYPE_CHECKING, Any, Callable

from ..hub import ActionError
from .ledger import Ledger
from .tuning import SHOP_GROUPS, Tuning

if TYPE_CHECKING:
    from ..collectors.pet import PetBrain

BOND = ["Stranger", "Wary", "Curious", "Warming up", "Friendly", "Trusting", "Attached", "Lap cat", "Shadow", "Best friends"]
COUNTERS = ("feed", "treat", "pet", "play", "focus", "laser", "laser_rounds", "pet_xp", "hf_xp")
UNLOCK_TEXT = {
    "blink": "Slow-blinks when you pet it", "come": "Always comes when called", "gift": "Brings you a gift every day",
    "music_nap": "Naps on the Music widget", "highfive": "High five: tap its raised paw",
    "greet": "Greets you when the app opens", "follow": "Follows your pointer between widgets",
    "golden": "Brings a golden gift every week", "best_friends": "Best friends!",
}
GAMES = ("laser",)  # room for treat catch and mouse hunt
SURFACES = ("phone", "desk")
EVENTS_KEPT = 20


def day_of(t: float) -> str:
    return dt.datetime.fromtimestamp(t).date().isoformat()


def week_of(t: float) -> str:
    y, w, _ = dt.datetime.fromtimestamp(t).isocalendar()
    return f"{y}-W{w:02d}"


def next_midnight(t: float) -> float:
    d = dt.datetime.fromtimestamp(t).date() + dt.timedelta(days=1)
    return dt.datetime.combine(d, dt.time()).timestamp()


def level_for(xp: float, levels: list[int]) -> int:
    return max(i + 1 for i, need in enumerate(levels) if xp >= need)


class Game:
    def __init__(self, brain: "PetBrain", ledger: Ledger, tuning: Tuning, saved: dict | None = None) -> None:
        self.b = brain
        self.ledger = ledger
        self.t = tuning
        t = brain.clock()
        self.xp = 0.0
        self.events: list[dict] = []
        self.next_event = 1
        self.day = day_of(t)
        self.counts = dict.fromkeys(COUNTERS, 0.0)
        self.streak = {"days": 0, "last": None, "start": None, "fed": False, "played": False}
        self.laser = {"best": 0, "rounds": {}}
        self.wearing: str | None = None
        if saved:
            self._load(saved)

    # ------------------------------------------------------------ persistence

    def _load(self, d: dict) -> None:
        self.xp = max(0.0, float(d.get("xp", 0) or 0))
        self.events = [e for e in d.get("events") or [] if isinstance(e, dict)][-EVENTS_KEPT:]
        self.next_event = int(d.get("next_event", 1) or 1)
        self.day = str(d.get("day") or self.day)
        self.counts.update({k: float(v) for k, v in (d.get("counts") or {}).items() if k in COUNTERS})
        if isinstance(d.get("streak"), dict):
            self.streak.update(d["streak"])
        if isinstance(d.get("laser"), dict):
            self.laser.update(d["laser"])
        w = d.get("wearing")
        self.wearing = w if isinstance(w, str) else None

    def dump(self) -> dict:
        return {"xp": self.xp, "events": self.events, "next_event": self.next_event, "day": self.day,
                "counts": self.counts, "streak": self.streak, "laser": self.laser, "wearing": self.wearing}

    @staticmethod
    def xp_from_bond(bond: float, levels: list[int]) -> float:
        """One-time move from the old 0-100 bond to XP, keeping the level (and progress in it)."""
        bond = max(0.0, min(100.0, bond))
        lvl = min(10, int(bond // 10) + 1)
        lo = levels[lvl - 1]
        hi = levels[lvl] if lvl < 10 else lo
        return lo + (bond - (lvl - 1) * 10) / 10 * (hi - lo)

    # ------------------------------------------------------------ time

    def roll(self, t: float) -> None:
        """A new local day: fresh counters and quests; the streak breaks if yesterday was missed."""
        today = day_of(t)
        if today == self.day:
            return
        self.day = today
        self.counts = dict.fromkeys(COUNTERS, 0.0)
        self.streak.update(fed=False, played=False)
        last = self.streak.get("last")
        yesterday = (dt.date.fromisoformat(today) - dt.timedelta(days=1)).isoformat()
        if last not in (today, yesterday):
            self.streak.update(days=0, start=None)
        self.laser["rounds"] = {k: v for k, v in self.laser["rounds"].items() if t - v < 3600}

    # ------------------------------------------------------------ events and coins

    def event(self, type_: str, text: str, coins: int = 0, **extra: Any) -> None:
        self.events.append({"id": self.next_event, "type": type_, "coins": coins, "text": text,
                            "at": int(self.b.clock() * 1000), **extra})
        self.next_event += 1
        del self.events[:-EVENTS_KEPT]

    def pay(self, kind: str, source: str, coins: int, text: str, daily: int = 0, type_: str = "coins") -> int:
        t = self.b.clock()
        p = self.ledger.pay(kind, source, coins, day_of(t), int(t * 1000), text, daily)
        if p.amount:
            self.event(type_, text, p.amount)
        return p.amount

    def earn(self, kind: str, source_id: str, text: str) -> int:
        """Work done on the laptop: focus | commit | print. Returns coins paid."""
        rule = self.t["earn"][kind]
        t = self.b.clock()
        self.roll(t)
        fresh = not self.ledger.has(f"{kind}:{source_id}")
        paid = self.pay(kind, f"{kind}:{source_id}", int(rule["coins"]), text, int(rule.get("daily", 0)))
        if kind == "focus" and fresh:
            self.count("focus", 1)
        return paid

    @property
    def coins(self) -> int:
        return self.ledger.balance()

    # ------------------------------------------------------------ bond XP

    @property
    def level(self) -> int:
        return level_for(self.xp, self.t.levels)

    def unlocked(self, name: str) -> bool:
        return self.level >= int(self.t["unlocks"][name])

    def add_xp(self, n: float) -> None:
        if n <= 0:
            return
        before = self.level
        self.xp += n
        for lvl in range(before + 1, self.level + 1):
            self._level_event(lvl)

    def set_level(self, lvl: int) -> None:
        """Test tools only (bond otherwise never goes down)."""
        lvl = max(1, min(10, lvl))
        before = self.level
        self.xp = float(self.t.levels[lvl - 1])
        for n in range(before + 1, lvl + 1):
            self._level_event(n)

    def _level_event(self, lvl: int) -> None:
        unlock = next((k for k, v in self.t["unlocks"].items() if int(v) == lvl), None)
        text = f"Bond level {lvl}" + (f" · {UNLOCK_TEXT.get(unlock, unlock)}" if unlock else "")
        self.event("level", text, 0, level=lvl, unlock=unlock)

    # ------------------------------------------------------------ what happened (from the screens / the needs side)

    def count(self, k: str, n: float) -> None:
        self.roll(self.b.clock())
        self.counts[k] = self.counts.get(k, 0) + n
        self._quests_check()

    def ate_bowl(self, food: str) -> None:
        f = self.t["food"].get(food) or self.t["food"]["kibble"]
        self.b.fun += float(f.get("fun", 0))
        self.add_xp(float(f.get("xp", 0)))
        rule = self.t["earn"]["first_feed"]
        self.pay("first_feed", f"feed:{self.day}", int(rule["coins"]), "First meal of the day", int(rule.get("daily", 1)))
        self.streak["fed"] = True
        self.count("feed", 1)
        self._streak_check()

    def ate_treat(self) -> None:
        self.add_xp(float(self.t["xp"]["treat"]))
        self.count("treat", 1)

    def stroked(self) -> None:
        x = self.t["xp"]
        give = max(0.0, min(float(x["pet"]), float(x["pet_daily"]) - self.counts["pet_xp"]))
        self.counts["pet_xp"] += give
        self.add_xp(give)
        self.count("pet", 1)

    def played(self, secs: float) -> None:
        secs = max(0.0, min(600.0, float(secs)))
        if not secs:
            return
        self.add_xp(float(self.t["xp"]["play_per_min"]) * secs / 60)
        self.streak["played"] = True
        self.count("play", secs)
        self._streak_check()

    def highfive(self) -> None:
        if not self.unlocked("highfive"):
            raise ActionError("bad_request", "Not unlocked yet")
        x = self.t["xp"]
        give = max(0.0, min(float(x["highfive"]), float(x["highfive_daily"]) - self.counts["hf_xp"]))
        self.counts["hf_xp"] += give
        self.add_xp(give)

    # ------------------------------------------------------------ gifts

    def gift_ready(self) -> str | None:
        t = self.b.clock()
        if self.unlocked("golden") and not self.ledger.has(f"golden:{week_of(t)}"):
            return "golden"
        if self.unlocked("gift") and not self.ledger.has(f"gift:{day_of(t)}"):
            return "daily"
        return None

    def claim_gift(self) -> int:
        kind = self.gift_ready()
        t = self.b.clock()
        name = self.b.name or "your cat"
        if kind == "golden":
            return self.pay("gift", f"golden:{week_of(t)}", int(self.t["earn"]["golden_gift"]),
                            f"A golden gift from {name}", type_="gift")
        if kind == "daily":
            e = self.t["earn"]
            n = random.Random(f"gift:{day_of(t)}").randint(int(e["gift_min"]), int(e["gift_max"]))
            return self.pay("gift", f"gift:{day_of(t)}", n, f"A gift from {name}", type_="gift")
        raise ActionError("bad_request", "No gift today")

    # ------------------------------------------------------------ shop

    def buy(self, item: str) -> int:
        found = self.t.item(item)
        if not found or found[0] == "food":
            raise ActionError("bad_request", f"{item!r} isn't in the shop")
        group, entry = found
        if item in self.ledger.owned():
            raise ActionError("bad_request", f"You already have the {entry['name'].lower()}")
        t = self.b.clock()
        missing = self.ledger.spend(f"own:{item}", int(entry["price"]), day_of(t), int(t * 1000), entry["name"])
        if missing:
            raise ActionError("bad_request", f"Need {missing} more coins")
        return self.coins

    def pay_for_food(self, food: str, bowl_id: int) -> None:
        f = self.t["food"].get(food)
        if f is None:
            raise ActionError("bad_request", f"{food!r} isn't food")
        if int(f["price"]) <= 0:
            return
        t = self.b.clock()
        missing = self.ledger.spend(f"buy:{food}:{bowl_id}:{uuid.uuid4().hex[:6]}", int(f["price"]), day_of(t),
                                    int(t * 1000), f["name"])
        if missing:
            raise ActionError("bad_request", f"Need {missing} more coins")

    def wear(self, item: str | None) -> None:
        if item is not None and (item not in self.t["accessories"] or item not in self.ledger.owned()):
            raise ActionError("bad_request", "You don't have that yet")
        self.wearing = item

    def place(self, p: dict) -> None:
        surface, item = p.get("surface"), p.get("item")
        if surface not in SURFACES or item not in self.t["furniture"] or item not in self.ledger.owned():
            raise ActionError("bad_request", "Can't place that")
        page, card, fx = p.get("page"), p.get("card"), p.get("fx")
        if not isinstance(page, str) or not page.isalnum() or len(page) > 24:
            raise ActionError("bad_request", "Bad page")
        if not isinstance(card, int) or not 0 <= card < 64:
            raise ActionError("bad_request", "Bad card")
        if not isinstance(fx, (int, float)) or not math.isfinite(fx):
            raise ActionError("bad_request", "Bad position")
        self.ledger.place(surface, item, page, card, max(0.0, min(1.0, float(fx))))

    def unplace(self, p: dict) -> None:
        if p.get("surface") not in SURFACES or not isinstance(p.get("item"), str):
            raise ActionError("bad_request", "Can't put that away")
        self.ledger.unplace(p["surface"], p["item"])

    # ------------------------------------------------------------ mini-games

    def game_block(self) -> str | None:
        """Why a round can't start: asleep | sulking | tired (None = it can)."""
        if self.b.asleep:
            return "asleep"
        if self.b.mood == "angry":
            return "sulking"
        if self.b.energy < float(self.t["laser"]["min_energy"]):
            return "tired"
        return None

    def game_start(self, game: str) -> dict:
        if game not in GAMES:
            raise ActionError("bad_request", f"Unknown game {game!r}")
        why = self.game_block()
        if why:
            raise ActionError("busy", {"asleep": "Asleep", "sulking": "Sulking", "tired": "Too tired"}[why])
        L = self.t["laser"]
        self.b.energy = max(0.0, self.b.energy - float(L["energy_cost"]))
        rid = uuid.uuid4().hex[:12]
        self.laser["rounds"][rid] = self.b.clock()
        self.b.last_touch = self.b.clock()
        return {"round": rid, "seconds": int(L["seconds"])}

    def game_finish(self, game: str, rid: Any, score: Any) -> dict:
        L = self.t["laser"]
        t = self.b.clock()
        started = self.laser["rounds"].pop(rid, None) if isinstance(rid, str) else None
        if started is None or t - started > float(L["seconds"]) * 3 + 30:
            raise ActionError("bad_request", "That round is over")
        if not isinstance(score, (int, float)) or not math.isfinite(score):
            raise ActionError("bad_request", "Bad score")
        score = max(0, min(int(L["max_score"]), int(score)))
        self.roll(t)
        paid_round = self.counts["laser_rounds"] < int(L["paid_rounds"])
        self.counts["laser_rounds"] += 1
        coins = min(score // max(1, int(L["points_per_coin"])), int(L["max_coins"])) if paid_round else 0
        paid = self.pay("laser", f"laser:{rid}", coins, f"Laser chase: {score} points") if coins else 0
        best = score > int(self.laser.get("best", 0))
        self.laser["best"] = max(int(self.laser.get("best", 0)), score)
        self.add_xp(float(self.t["xp"]["laser_round"]))
        self.counts["laser"] = max(self.counts["laser"], score)
        self.played(float(L["seconds"]))
        return {"coins": paid, "score": score, "best": self.laser["best"], "new_best": best, "paid_round": paid_round}

    # ------------------------------------------------------------ quests and streak

    def quest_ids(self) -> list[str]:
        q = self.t["quests"]
        pool = list(q["pool"])
        random.Random(f"quests:{self.day}").shuffle(pool)
        out, kinds = [], set()
        for x in pool:
            if x["kind"] not in kinds:
                out.append(x)
                kinds.add(x["kind"])
            if len(out) >= int(q["per_day"]):
                break
        return [x["id"] for x in out]

    def quests(self) -> list[dict]:
        name = self.b.name or "your cat"
        pool = {x["id"]: x for x in self.t["quests"]["pool"]}
        out = []
        for qid in self.quest_ids():
            x = pool[qid]
            prog = min(int(x["goal"]), int(self.counts.get(x["kind"], 0)))
            out.append({"id": qid, "text": x["text"].format(name=name), "goal": int(x["goal"]), "progress": prog,
                        "done": prog >= int(x["goal"])})
        return out

    def _quests_check(self) -> None:
        q = self.t["quests"]
        items = self.quests()
        for it in items:
            if it["done"]:
                if self.pay("quest", f"quest:{self.day}:{it['id']}", int(q["coins"]), f"Quest: {it['text']}", type_="quest"):
                    self.add_xp(float(self.t["xp"]["quest"]))
        if items and all(i["done"] for i in items):
            self.pay("quest", f"quests:{self.day}", int(q["all_bonus"]), "All of today's quests", type_="quest")

    def _streak_check(self) -> None:
        s = self.streak
        if not (s["fed"] and s["played"]) or s.get("last") == self.day:
            return
        yesterday = (dt.date.fromisoformat(self.day) - dt.timedelta(days=1)).isoformat()
        if s.get("last") == yesterday:
            s["days"] = int(s.get("days", 0)) + 1
        else:
            s["days"], s["start"] = 1, self.day
        s["last"] = self.day
        for r in self.t["streak"]["rewards"]:
            if s["days"] == int(r["days"]):
                self.pay("streak", f"streak{r['days']}:{s['start']}", int(r["coins"]), f"{s['days']}-day care streak",
                         type_="streak")

    def streak_view(self) -> dict:
        s = self.streak
        nxt = next(({"days": int(r["days"]), "coins": int(r["coins"])} for r in self.t["streak"]["rewards"]
                    if int(r["days"]) > int(s.get("days", 0))), None)
        return {"days": int(s.get("days", 0)), "today_fed": bool(s["fed"]), "today_played": bool(s["played"]), "next": nxt}

    # ------------------------------------------------------------ snapshot

    def snapshot(self, surface_items: Callable[[], dict] | None = None) -> dict:
        lv = self.t.levels
        lvl = self.level
        unl = [k for k, v in self.t["unlocks"].items() if lvl >= int(v)]
        L = self.t["laser"]
        why = self.game_block()
        return {
            "coins": self.coins, "xp": int(self.xp), "level": lvl, "bond_name": BOND[lvl - 1],
            "level_xp": int(self.xp - lv[lvl - 1]), "next_xp": (lv[lvl] - lv[lvl - 1]) if lvl < 10 else None,
            "bond": round(min(100.0, (lvl - 1) * 10 + (10 * (self.xp - lv[lvl - 1]) / (lv[lvl] - lv[lvl - 1]) if lvl < 10 else 0)), 1),
            "unlocked": unl, "owned": sorted(self.ledger.owned()), "wearing": self.wearing,
            "placements": self.ledger.placements(), "gift_ready": self.gift_ready(),
            "streak": self.streak_view(),
            "quests": {"day": self.day, "items": self.quests(),
                       "bonus_done": self.ledger.has(f"quests:{self.day}"),
                       "resets_at": int(next_midnight(self.b.clock()) * 1000)},
            "laser": {"best": int(self.laser.get("best", 0)), "paid_today": int(min(self.counts["laser_rounds"], L["paid_rounds"])),
                      "paid_max": int(L["paid_rounds"]), "can_start": why is None, "why": why},
            "events": self.events, "catalog": self.t.catalog(),
            "rules": {"unlocks": {k: int(v) for k, v in self.t["unlocks"].items()},
                      "laser": {k: L[k] for k in ("seconds", "hit_radius", "combo_cards", "combo_mult")}},
        }
