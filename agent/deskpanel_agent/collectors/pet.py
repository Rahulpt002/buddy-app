"""The desk cat's needs, bond and settings (topic `pet`, actions `pet.*`).

The cat is drawn by each screen (the phone and the desk page), which decide where it walks and
what it does. What it *feels* lives here, so every screen shows the same cat: hunger, energy and
fun drift in real time (the design preview ran them 60x faster), bond grows with care, and a
food bowl or treat put out from one screen shows up on all of them. Saved in the agent's store,
so the cat survives restarts.

Screens report what happened (`pet.event`), the agent applies the effect and publishes at once.
"""
from __future__ import annotations

import asyncio
import logging
import math
import time
import unicodedata
from typing import Any, Callable

from pydantic import ValidationError

from ..hub import ActionError, Progress
from ..protocol import PetData, PetSettings
from ..storage import Store
from .base import BaseProvider

log = logging.getLogger(__name__)

KEY = "pet"
BOND = ["Stranger", "Wary", "Curious", "Warming up", "Friendly", "Trusting", "Attached", "Lap cat", "Shadow", "Best friends"]
MOODS = ("happy", "playful", "content", "hungry", "sleepy", "sad", "angry")

# Per second, in real time (the design's preview rates / 60).
HUNGER_AWAKE, HUNGER_ASLEEP = 0.007, 0.00233    # fed -> hungry in ~2.7 h
ENERGY_AWAKE, ENERGY_NAP = 0.00333, 0.075        # rested -> sleepy in ~6 h; a nap takes ~20 min
FUN_AWAKE, FUN_ASLEEP = 0.00667, 0.00133         # played -> bored in ~2 h
ANNOY_DECAY = 0.087                              # a sulk wears off in a few minutes
BOND_DECAY, BOND_DECAY_STARVING = 0.000133, 0.002
SAD_AFTER_S = 20 * 60                            # bored and nobody around for this long
BEG_LONG_S = 30 * 60                             # a meal after a long wait builds less bond
ITEM_TTL_S = 120                                 # food nobody's cat came for gets eaten anyway
GAP_S, GAP_MAX_S = 60, 8 * 3600                  # agent not running / Mac asleep: the cat slept
WAKE_AT = 100.0
MAX_TREATS = 5
NAME_MAX = 14


def _clamp(v: float, lo: float = 0.0, hi: float = 100.0) -> float:
    return max(lo, min(hi, v))


def clean_name(s: Any) -> str:
    s = "".join(c for c in str(s or "") if unicodedata.category(c)[0] != "C")
    return " ".join(s.split())[:NAME_MAX].strip()


class PetBrain:
    """All the rules, no I/O. Times are wall-clock seconds (they survive restarts)."""

    def __init__(self, clock: Callable[[], float] = time.time, saved: dict | None = None) -> None:
        self.clock = clock
        t = clock()
        self.name = "Mochi"
        self.settings = PetSettings()
        self.hunger, self.energy, self.fun, self.bond, self.annoy = 26.0, 82.0, 64.0, 46.0, 0.0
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
        if saved:
            self._load(saved)
        else:
            self.log("Moved in")
        self.mood = self.compute_mood(t)

    # ------------------------------------------------------------ persistence

    def _load(self, d: dict) -> None:
        self.name = clean_name(d.get("name", self.name))
        try:
            self.settings = PetSettings.model_validate(d.get("settings") or {})
        except ValidationError:
            self.settings = PetSettings()
        for k in ("hunger", "energy", "fun", "bond", "annoy"):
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
            "fun": self.fun, "bond": self.bond, "annoy": self.annoy, "asleep": self.asleep,
            "happy_until": self.happy_until, "last_touch": self.last_touch, "beg_since": self.beg_since,
            "bowl": self.bowl, "treats": self.treats, "diary": self.diary, "next_id": self.next_id, "at": self.at,
        }

    # ------------------------------------------------------------ time

    def level(self) -> int:
        return int(_clamp(math.floor(self.bond / 10) + 1, 1, 10))

    def log(self, text: str, t: float | None = None) -> None:
        self.diary.insert(0, {"at": int((t if t is not None else self.clock()) * 1000), "text": text})
        del self.diary[6:]

    def compute_mood(self, t: float) -> str:
        if self.asleep:
            return "sleepy"
        if self.annoy > 50 or self.hunger >= 97:
            return "angry"
        if self.hunger > 70:
            return "hungry"
        if self.energy < 22:
            return "sleepy"
        if self.fun < 16 and t - self.last_touch > SAD_AFTER_S:
            return "sad"
        if t < self.happy_until:
            return "happy"
        if self.fun < 52 and self.energy > 40:
            return "playful"
        return "content"

    def advance(self, t: float | None = None) -> None:
        """Let time pass up to t. A long gap (agent stopped, Mac asleep) counts as a nap."""
        t = self.clock() if t is None else t
        dt = t - self.at
        if dt <= 0:
            self.at = t
            return
        gap = dt > GAP_S
        if gap:
            dt = min(dt, GAP_MAX_S)
        asleep = self.asleep or gap
        self.hunger += (HUNGER_ASLEEP if asleep else HUNGER_AWAKE) * dt
        self.energy += (ENERGY_NAP if asleep else -ENERGY_AWAKE) * dt
        self.fun -= (FUN_ASLEEP if asleep else FUN_AWAKE) * dt
        self.annoy -= ANNOY_DECAY * dt
        if not gap:
            self.bond -= (BOND_DECAY_STARVING if self.hunger > 90 else BOND_DECAY) * dt
        if self.hunger >= 97:
            self.annoy = max(self.annoy, 62)
        self._clamp_all()
        if self.asleep and self.energy >= WAKE_AT:
            self.asleep = False
        self.at = t
        self._expire_items(t)
        self._update_mood(t)

    def _clamp_all(self) -> None:
        for k in ("hunger", "energy", "fun", "bond", "annoy"):
            setattr(self, k, _clamp(getattr(self, k)))

    def _update_mood(self, t: float) -> None:
        m = self.compute_mood(t)
        if m == self.mood:
            return
        self.mood = m
        if m == "angry":
            self.log("Got angry waiting for dinner" if self.hunger >= 97 else "Got annoyed", t)
        elif m == "hungry":
            self.beg_since = t
        elif m == "sad":
            self.log("Felt ignored", t)

    def _expire_items(self, t: float) -> None:
        if self.bowl and t - self.bowl["at"] / 1000 > ITEM_TTL_S:
            self._eat_bowl(t)
        for it in list(self.treats):
            if t - it["at"] / 1000 > ITEM_TTL_S:
                self._eat_treat(it, t)

    # ------------------------------------------------------------ food

    def _new_item(self, t: float) -> dict:
        it = {"id": self.next_id, "at": int(t * 1000)}
        self.next_id += 1
        return it

    def feed(self) -> int:
        t = self.clock()
        self.advance(t)
        if self.bowl is None:
            self.bowl = self._new_item(t)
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
        self.bowl = None
        self.hunger = 3
        self.bond += 1 if self.beg_since and t - self.beg_since > BEG_LONG_S else 5
        self.fun += 10
        self.annoy = max(0.0, self.annoy - 60)
        self.beg_since = 0
        self.happy_until = t + 14
        self.log("Ate a full bowl", t)
        self._clamp_all()

    def _eat_treat(self, it: dict, t: float) -> None:
        self.treats.remove(it)
        self.hunger = max(0.0, self.hunger - 12)
        self.bond += 3
        self.fun += 6
        self.annoy = max(0.0, self.annoy - 35)
        self.log("Ate a treat", t)
        self._clamp_all()

    # ------------------------------------------------------------ what the screens report

    def event(self, kind: str, p: dict) -> None:
        t = self.clock()
        self.advance(t)
        if kind == "stroke":
            self.last_touch = t
            self.bond += 1.2
            self.fun += 3
            self.annoy = max(0.0, self.annoy - 4)
            self.happy_until = max(self.happy_until, t + 5)
            if p.get("first"):
                self.log("Got some pets", t)
        elif kind == "hiss":
            self.last_touch = t
            self.bond -= 2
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
            fun = p.get("fun", 0)
            if not isinstance(fun, (int, float)) or not math.isfinite(fun):
                raise ActionError("bad_request", "fun must be a number")
            self.fun += _clamp(float(fun), 0, 30)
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
            self.fun, self.last_touch = 4.0, t - SAD_AFTER_S - 60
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

    def snapshot(self) -> PetData:
        ms = lambda v: int(v * 1000) if v else 0  # noqa: E731
        lvl = self.level()
        return PetData(
            name=self.name, settings=self.settings, hunger=round(self.hunger, 1), energy=round(self.energy, 1),
            fun=round(self.fun, 1), bond=round(self.bond, 1), annoy=round(self.annoy, 1), mood=self.mood,
            asleep=self.asleep, happy_until=ms(self.happy_until), last_touch=ms(self.last_touch),
            beg_since=ms(self.beg_since), level=lvl, bond_name=BOND[lvl - 1], bowl=self.bowl,
            treats=self.treats, diary=self.diary,
        )

    def signature(self) -> tuple:
        return (round(self.hunger), round(self.energy), round(self.fun), round(self.bond), self.mood,
                self.asleep, self.name, self.settings, self.bowl and self.bowl["id"], len(self.treats), len(self.diary))


class PetCollector(BaseProvider):
    topics = ("pet",)
    TICK_S = 5.0
    REPUBLISH_S = 60.0
    SAVE_S = 60.0

    def __init__(self, store: Store | None = None, clock: Callable[[], float] = time.time) -> None:
        super().__init__()
        self.store = store or Store()
        self.clock = clock
        self.brain = PetBrain(clock, self._saved())
        self._sig: tuple | None = None
        self._pub_at = 0.0
        self.actions = {
            "pet.feed": self._feed, "pet.treat": self._treat, "pet.ate": self._ate, "pet.event": self._event,
            "pet.mood": self._mood, "pet.nap": self._nap, "pet.settings": self._settings,
        }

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

    def push(self, force: bool = True) -> None:
        sig = self.brain.signature()
        now = self.clock()
        if force or sig != self._sig or now - self._pub_at >= self.REPUBLISH_S:
            self._sig, self._pub_at = sig, now
            self.publish("pet", self.brain.snapshot())

    async def run(self) -> None:
        saved_at = self.clock()
        while True:
            await asyncio.sleep(self.TICK_S)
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

    # ------------------------------------------------------------ actions

    async def _feed(self, p: dict, progress: Progress) -> dict:
        bowl = self.brain.feed()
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
