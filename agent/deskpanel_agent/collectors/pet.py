"""The desk cat (topic `pet`, actions `pet.*`): needs and moods here, the game layer (coins, shop,
bond XP, quests, streak, mini-games) in ../game.

The cat is drawn by each screen (the phone and the desk page), which decide where it walks and
what it does. What it *feels* and *owns* lives here, so every screen shows the same cat: hunger,
energy and fun drift in real time, bond XP grows with care and never drops, and food put out from
one screen shows up on all of them. Saved in the agent's SQLite store. Numbers: game/tuning.toml.

Screens report what happened (`pet.event`, `pet.earn`...), the agent applies it and publishes at once.
No punishment: the worst outcome is sulking; nobody watching (or the agent not running) never
makes the cat angry, because hunger stops at "hungry" then.
"""
from __future__ import annotations

import asyncio
import logging
import math
import time
import unicodedata
import uuid
from pathlib import Path
from typing import Any, Callable

from pydantic import ValidationError

from ..game.game import Game, day_of
from ..game.ledger import Ledger
from ..game.tuning import Tuning
from ..hub import ActionError, Progress
from ..protocol import PetData, PetSettings
from ..storage import Store
from .base import BaseProvider

log = logging.getLogger(__name__)

KEY = "pet"
MOODS = ("happy", "playful", "content", "hungry", "sleepy", "sad", "angry")
MAX_TREATS = 5
NAME_MAX = 14
ANGRY_HUNGER = 97


def _clamp(v: float, lo: float = 0.0, hi: float = 100.0) -> float:
    return max(lo, min(hi, v))


def clean_name(s: Any) -> str:
    s = "".join(c for c in str(s or "") if unicodedata.category(c)[0] != "C")
    return " ".join(s.split())[:NAME_MAX].strip()


class PetBrain:
    """All the rules, no network. Times are wall-clock seconds (they survive restarts)."""

    def __init__(self, clock: Callable[[], float] = time.time, saved: dict | None = None,
                 store: Store | None = None, tuning: Tuning | None = None) -> None:
        self.clock = clock
        self.tuning = tuning or Tuning()
        self.store = store or Store(Path(":memory:"))
        t = clock()
        self.name = "Mochi"
        self.settings = PetSettings()
        self.hunger, self.energy, self.fun, self.annoy = 26.0, 82.0, 64.0, 0.0
        self.asleep = False
        self.happy_until = 0.0
        self.last_touch = t
        self.beg_since = 0.0
        self.bowl: dict | None = None
        self.treats: list[dict] = []
        self.diary: list[dict] = []
        self.next_id = 1
        self.at = t
        self.mood = "content"
        self.watched = False  # a screen is showing the cat (hub subscribers)
        self.game = Game(self, Ledger(self.store), self.tuning, (saved or {}).get("game"))
        if saved:
            self._load(saved)
            if "game" not in saved:  # from before the game: keep the bond level as XP
                self.game.xp = Game.xp_from_bond(float(saved.get("bond", 46) or 0), self.tuning.levels)
        else:
            self.game.xp = Game.xp_from_bond(46, self.tuning.levels)
            self.log("Moved in")
        self.mood = self.compute_mood(t)

    @property
    def n(self) -> dict:
        return self.tuning["needs"]

    # ------------------------------------------------------------ persistence

    def _load(self, d: dict) -> None:
        self.name = clean_name(d.get("name", self.name))
        try:
            self.settings = PetSettings.model_validate(d.get("settings") or {})
        except ValidationError:
            self.settings = PetSettings()
        for k in ("hunger", "energy", "fun", "annoy"):
            v = d.get(k)
            if isinstance(v, (int, float)) and math.isfinite(v):
                setattr(self, k, _clamp(float(v)))
        self.asleep = bool(d.get("asleep", False))
        for k in ("happy_until", "last_touch", "beg_since", "at"):
            v = d.get(k)
            if isinstance(v, (int, float)) and math.isfinite(v):
                setattr(self, k, float(v))
        self.bowl = d.get("bowl") if isinstance(d.get("bowl"), dict) else None
        self.treats = [x for x in d.get("treats") or [] if isinstance(x, dict)][:MAX_TREATS]
        self.diary = [x for x in d.get("diary") or [] if isinstance(x, dict)][:6]
        self.next_id = int(d.get("next_id", 1) or 1)

    def dump(self) -> dict:
        return {
            "name": self.name, "settings": self.settings.model_dump(), "hunger": self.hunger, "energy": self.energy,
            "fun": self.fun, "annoy": self.annoy, "asleep": self.asleep,
            "happy_until": self.happy_until, "last_touch": self.last_touch, "beg_since": self.beg_since,
            "bowl": self.bowl, "treats": self.treats, "diary": self.diary, "next_id": self.next_id, "at": self.at,
            "game": self.game.dump(),
        }

    # ------------------------------------------------------------ time

    def log(self, text: str, t: float | None = None) -> None:
        self.diary.insert(0, {"at": int((t if t is not None else self.clock()) * 1000), "text": text})
        del self.diary[6:]

    def compute_mood(self, t: float) -> str:
        if self.asleep:
            return "sleepy"
        if self.annoy > 50 or self.hunger >= ANGRY_HUNGER:
            return "angry"
        if self.hunger > 70:
            return "hungry"
        if self.energy < 22:
            return "sleepy"
        if self.fun < 16 and t - self.last_touch > float(self.n["sad_after_min"]) * 60:
            return "sad"
        if t < self.happy_until:
            return "happy"
        if self.fun < 52 and self.energy > 40:
            return "playful"
        return "content"

    def advance(self, t: float | None = None) -> None:
        """Let time pass up to t. A long gap (agent stopped, Mac asleep) counts as a nap; while
        nobody is watching, hunger stops at "hungry" so the cat is never angry about it."""
        n = self.n
        t = self.clock() if t is None else t
        dt = t - self.at
        if dt <= 0:
            self.at = t
            return
        gap = dt > float(n["gap_s"])
        if gap:
            dt = min(dt, float(n["gap_max_h"]) * 3600)
        away = gap or not self.watched
        asleep = self.asleep or gap
        hunger = self.hunger + float(n["hunger_asleep" if asleep else "hunger_awake"]) * dt
        if away:
            hunger = min(hunger, max(float(n["away_hunger_cap"]), self.hunger))
        self.hunger = hunger
        self.energy += (float(n["energy_nap"]) if asleep else -float(n["energy_awake"])) * dt
        self.fun -= float(n["fun_asleep" if asleep else "fun_awake"]) * dt
        self.annoy -= float(n["annoy_decay"]) * dt
        if self.hunger >= ANGRY_HUNGER and not away:
            self.annoy = max(self.annoy, 62)
        self._clamp_all()
        if self.asleep and self.energy >= float(n["wake_at"]):
            self.asleep = False
        self.at = t
        self.game.roll(t)
        self._expire_items(t)
        self._update_mood(t)

    def _clamp_all(self) -> None:
        for k in ("hunger", "energy", "fun", "annoy"):
            setattr(self, k, _clamp(getattr(self, k)))

    def _update_mood(self, t: float) -> None:
        m = self.compute_mood(t)
        if m == self.mood:
            return
        self.mood = m
        if m == "angry":
            self.log("Got angry waiting for dinner" if self.hunger >= ANGRY_HUNGER else "Got annoyed", t)
        elif m == "hungry":
            self.beg_since = t
        elif m == "sad":
            self.log("Felt ignored", t)

    def _expire_items(self, t: float) -> None:
        ttl = float(self.n["item_ttl_s"])
        if self.bowl and t - self.bowl["at"] / 1000 > ttl:
            self._eat_bowl(t)
        for it in list(self.treats):
            if t - it["at"] / 1000 > ttl:
                self._eat_treat(it, t)

    # ------------------------------------------------------------ food

    def _new_item(self, t: float, **extra: Any) -> dict:
        it = {"id": self.next_id, "at": int(t * 1000), **extra}
        self.next_id += 1
        return it

    def feed(self, food: str = "kibble") -> int:
        t = self.clock()
        self.advance(t)
        if self.bowl is None:
            if food not in self.tuning["food"]:
                raise ActionError("bad_request", f"{food!r} isn't food")
            self.game.pay_for_food(food, self.next_id)
            self.bowl = self._new_item(t, food=food)
            self.last_touch = t
        return self.bowl["id"]

    def treat(self) -> int:
        t = self.clock()
        self.advance(t)
        if len(self.treats) >= MAX_TREATS:
            raise ActionError("busy", "That's plenty of treats for now")
        it = self._new_item(t)
        self.treats.append(it)
        self.last_touch = t
        return it["id"]

    def ate(self, bowl: Any = None, treat: Any = None) -> bool:
        t = self.clock()
        self.advance(t)
        if bowl is not None and self.bowl and self.bowl["id"] == bowl:
            self._eat_bowl(t)
        elif treat is not None and (it := next((x for x in self.treats if x["id"] == treat), None)):
            self._eat_treat(it, t)
        else:
            return False
        self._update_mood(t)
        return True

    def _eat_bowl(self, t: float) -> None:
        food = (self.bowl or {}).get("food", "kibble")
        self.bowl = None
        self.hunger = 3
        self.annoy = max(0.0, self.annoy - 60)
        self.beg_since = 0
        self.happy_until = t + 14
        name = str((self.tuning["food"].get(food) or {}).get("name", food)).lower()
        self.log("Ate a full bowl" if food == "kibble" else f"Ate a bowl of {name}", t)
        self.game.ate_bowl(food)
        self._clamp_all()

    def _eat_treat(self, it: dict, t: float) -> None:
        self.treats.remove(it)
        self.hunger = max(0.0, self.hunger - 12)
        self.fun += 6
        self.annoy = max(0.0, self.annoy - 35)
        self.log("Ate a treat", t)
        self.game.ate_treat()
        self._clamp_all()

    # ------------------------------------------------------------ what the screens report

    def event(self, kind: str, p: dict) -> None:
        t = self.clock()
        self.advance(t)
        if kind == "stroke":
            self.last_touch = t
            self.fun += 3
            self.annoy = max(0.0, self.annoy - 4)
            self.happy_until = max(self.happy_until, t + 5)
            if p.get("first"):
                self.log("Got some pets", t)
            self.game.stroked()
        elif kind == "hiss":  # no bond loss any more: it just sulks a bit longer
            self.last_touch = t
            self.annoy += 6
        elif kind == "overstim":
            self.last_touch = t
            self.annoy += 66
            self.log("Got overstimulated", t)
        elif kind == "woken":
            self.last_touch = t
            if self.asleep:
                self.asleep = False
                self.annoy += 10 if p.get("gentle") else 56
                self.log("Was woken up", t)
        elif kind == "picked":
            self.last_touch = t
            self.annoy += 70
            self.log("Was picked up too many times", t)
        elif kind == "landed":
            self.annoy += 14
        elif kind == "sleep":
            if not self.asleep:
                self.asleep = True
                self.log("Fell asleep on the warm laptop card" if p.get("warm") else "Curled up for a nap", t)
        elif kind == "wake":
            self.asleep = False
        elif kind == "play":
            fun, secs = p.get("fun", 0), p.get("secs", 0)
            if not all(isinstance(v, (int, float)) and math.isfinite(v) for v in (fun, secs)):
                raise ActionError("bad_request", "fun and secs must be numbers")
            self.fun += _clamp(float(fun), 0, 30)
            self.last_touch = t
            self.game.played(float(secs))
        elif kind == "touch":
            self.last_touch = t
        elif kind == "laser":
            self.last_touch = t
            self.log("Chased the laser dot", t)
        else:
            raise ActionError("bad_request", f"Unknown pet event {kind!r}")
        self._clamp_all()
        self._update_mood(t)

    def set_mood(self, m: str) -> None:
        """The Pet tab's "Try a mood" chips."""
        if m not in MOODS:
            raise ActionError("bad_request", f"Unknown mood {m!r}")
        t = self.clock()
        self.advance(t)
        self.hunger, self.energy, self.fun, self.annoy = 22.0, 80.0, 66.0, 0.0
        self.happy_until, self.beg_since, self.last_touch, self.asleep = 0, 0, t, False
        if m == "happy":
            self.happy_until = t + 25
        elif m == "playful":
            self.fun, self.energy = 30.0, 95.0
        elif m == "hungry":
            self.hunger = 82.0
        elif m == "sleepy":
            self.energy = 10.0
        elif m == "sad":
            self.fun, self.last_touch = 4.0, t - float(self.n["sad_after_min"]) * 60 - 60
        elif m == "angry":
            self.annoy = 80.0
        self._update_mood(t)

    def nap(self) -> None:
        t = self.clock()
        self.advance(t)
        self.last_touch = t
        self.energy = min(self.energy, 12)
        self.annoy = 0
        self._update_mood(t)

    def update_settings(self, p: dict) -> None:
        if "name" in p:
            self.name = clean_name(p["name"])
        fields = {k: v for k, v in p.items() if k in PetSettings.model_fields}
        if fields:
            try:
                self.settings = PetSettings.model_validate({**self.settings.model_dump(), **fields})
            except ValidationError as e:
                raise ActionError("bad_request", "Invalid pet setting") from e

    # ------------------------------------------------------------ snapshot

    def snapshot(self, debug: bool = False) -> PetData:
        ms = lambda v: int(v * 1000) if v else 0  # noqa: E731
        return PetData.model_validate({
            "name": self.name, "settings": self.settings.model_dump(), "hunger": round(self.hunger, 1),
            "energy": round(self.energy, 1), "fun": round(self.fun, 1), "annoy": round(self.annoy, 1),
            "mood": self.mood, "asleep": self.asleep, "happy_until": ms(self.happy_until),
            "last_touch": ms(self.last_touch), "beg_since": ms(self.beg_since), "bowl": self.bowl,
            "treats": self.treats, "diary": self.diary, "debug": debug, **self.game.snapshot(),
        })

    def signature(self) -> tuple:
        g = self.game
        return (round(self.hunger), round(self.energy), round(self.fun), self.mood, self.asleep, self.name,
                self.settings, self.bowl and self.bowl["id"], len(self.treats), len(self.diary), int(g.xp),
                g.next_event, g.day, g.gift_ready(), g.game_block(), g.coins)


class PetCollector(BaseProvider):
    topics = ("pet",)
    TICK_S = 5.0
    REPUBLISH_S = 60.0
    SAVE_S = 60.0

    def __init__(self, store: Store | None = None, clock: Callable[[], float] = time.time, debug: bool = False,
                 tuning: Tuning | None = None) -> None:
        super().__init__()
        self.store = store or Store()
        self._wall = clock
        self.offset = 0.0  # test tools: "+1 day"
        self.debug = debug
        self.tuning = tuning or Tuning()
        self.brain = PetBrain(self.clock, self._saved(), self.store, self.tuning)
        self._sig: tuple | None = None
        self._pub_at = 0.0
        self.actions = {
            "pet.feed": self._feed, "pet.treat": self._treat, "pet.ate": self._ate, "pet.event": self._event,
            "pet.mood": self._mood, "pet.nap": self._nap, "pet.settings": self._settings,
            "pet.buy": self._buy, "pet.wear": self._wear, "pet.place": self._place, "pet.unplace": self._unplace,
            "pet.earn": self._earn, "pet.gift.claim": self._gift, "pet.highfive": self._highfive,
            "pet.game.start": self._game_start, "pet.game.finish": self._game_finish,
        }
        if debug:
            self.actions["pet.debug"] = self._debug

    def clock(self) -> float:
        return self._wall() + self.offset

    def _saved(self) -> dict | None:
        try:
            d = self.store.get(KEY)
            return d if isinstance(d, dict) else None
        except Exception:  # noqa: BLE001
            log.warning("couldn't read the saved pet; starting fresh", exc_info=True)
            return None

    def save(self) -> None:
        try:
            self.store.set(KEY, self.brain.dump())
        except Exception:  # noqa: BLE001
            log.warning("couldn't save the pet", exc_info=True)

    async def setup(self) -> None:
        self.brain.advance()
        self.push()

    def on_demand(self, topic: str, wanted: bool) -> None:
        super().on_demand(topic, wanted)
        if topic == "pet":
            self.brain.advance()  # time so far ran with the old watched state
            self.brain.watched = wanted

    def push(self, force: bool = True) -> None:
        sig = self.brain.signature()
        now = self.clock()
        if force or sig != self._sig or now - self._pub_at >= self.REPUBLISH_S:
            self._sig, self._pub_at = sig, now
            self.publish("pet", self.brain.snapshot(self.debug))

    async def run(self) -> None:
        saved_at = self.clock()
        while True:
            await asyncio.sleep(self.TICK_S)
            self.tuning.reload()
            self.brain.advance()
            self.push(force=False)
            if self.clock() - saved_at >= self.SAVE_S:
                saved_at = self.clock()
                self.save()

    async def stop(self) -> None:
        await super().stop()
        self.save()

    def _changed(self) -> None:
        self.push()
        self.save()

    # ------------------------------------------------------------ earning from other collectors

    def earn(self, kind: str, source_id: str, text: str) -> int:
        """Called by the GitHub and printer collectors (commit | print), and pet.earn (focus)."""
        self.brain.advance()
        paid = self.brain.game.earn(kind, source_id, text)
        self._changed()
        return paid

    # ------------------------------------------------------------ actions

    async def _feed(self, p: dict, progress: Progress) -> dict:
        food = p.get("food", "kibble")
        bowl = self.brain.feed(food if isinstance(food, str) else "kibble")
        self._changed()
        return {"bowl": bowl}

    async def _treat(self, p: dict, progress: Progress) -> dict:
        tid = self.brain.treat()
        self._changed()
        return {"treat": tid}

    async def _ate(self, p: dict, progress: Progress) -> dict:
        bowl, treat = p.get("bowl"), p.get("treat")
        if bowl is None and treat is None:
            raise ActionError("bad_request", "bowl or treat id required")
        ok = self.brain.ate(bowl=bowl, treat=treat)
        self._changed()
        return {"applied": ok}

    async def _event(self, p: dict, progress: Progress) -> dict:
        kind = p.get("kind")
        if not isinstance(kind, str):
            raise ActionError("bad_request", "kind required")
        self.brain.event(kind, p)
        self._changed()
        return {}

    async def _mood(self, p: dict, progress: Progress) -> dict:
        self.brain.set_mood(str(p.get("mood", "")))
        self._changed()
        return {}

    async def _nap(self, p: dict, progress: Progress) -> dict:
        self.brain.nap()
        self._changed()
        return {}

    async def _settings(self, p: dict, progress: Progress) -> dict:
        self.brain.update_settings(p)
        self._changed()
        return {}

    async def _buy(self, p: dict, progress: Progress) -> dict:
        self.brain.advance()
        coins = self.brain.game.buy(str(p.get("item", "")))
        self._changed()
        return {"coins": coins}

    async def _wear(self, p: dict, progress: Progress) -> dict:
        item = p.get("item")
        self.brain.game.wear(item if isinstance(item, str) else None)
        self._changed()
        return {}

    async def _place(self, p: dict, progress: Progress) -> dict:
        self.brain.game.place(p)
        self._changed()
        return {}

    async def _unplace(self, p: dict, progress: Progress) -> dict:
        self.brain.game.unplace(p)
        self._changed()
        return {}

    async def _earn(self, p: dict, progress: Progress) -> dict:
        sid = p.get("id")
        if p.get("kind") != "focus" or not isinstance(sid, str) or not 0 < len(sid) <= 80:
            raise ActionError("bad_request", "Only focus sessions are reported by screens")
        return {"paid": self.earn("focus", sid, "Focus session")}

    async def _gift(self, p: dict, progress: Progress) -> dict:
        self.brain.advance()
        coins = self.brain.game.claim_gift()
        self._changed()
        return {"coins": coins}

    async def _highfive(self, p: dict, progress: Progress) -> dict:
        self.brain.advance()
        self.brain.game.highfive()
        self.brain.last_touch = self.clock()
        self._changed()
        return {}

    async def _game_start(self, p: dict, progress: Progress) -> dict:
        self.brain.advance()
        r = self.brain.game.game_start(str(p.get("game", "")))
        self.brain.log("Chased the laser dot")
        self._changed()
        return r

    async def _game_finish(self, p: dict, progress: Progress) -> dict:
        self.brain.advance()
        r = self.brain.game.game_finish(str(p.get("game", "")), p.get("round"), p.get("score"))
        self._changed()
        return r

    async def _debug(self, p: dict, progress: Progress) -> dict:
        """Mock-mode test tools."""
        op, n = p.get("op"), p.get("n")
        tag = uuid.uuid4().hex[:8]
        g = self.brain.game
        self.brain.advance()
        if op == "focus":
            self.earn("focus", f"mock-{tag}", "Focus session")
        elif op == "commit":
            self.earn("commit", f"mock{tag}", f"Commit {tag[:7]}")
        elif op == "print":
            self.earn("print", f"mock-{tag}", "3D print finished")
        elif op == "coins":
            g.pay("mock", f"mock:{tag}", int(n) if isinstance(n, int) and 0 < n <= 10000 else 50, "Test coins")
        elif op == "level":
            g.set_level(int(n) if isinstance(n, int) else 1)
        elif op == "day":
            self.offset += 86400
            self.brain.advance()
        else:
            raise ActionError("bad_request", f"Unknown test op {op!r}")
        self._changed()
        return {"day": day_of(self.clock())}
