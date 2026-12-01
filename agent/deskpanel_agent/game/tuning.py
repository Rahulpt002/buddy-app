"""Loads tuning.toml (every game number) and re-reads it when the file changes."""
from __future__ import annotations

import logging
import tomllib
from pathlib import Path
from typing import Any

log = logging.getLogger(__name__)

PATH = Path(__file__).with_name("tuning.toml")
SHOP_GROUPS = ("toys", "furniture", "accessories")
TOY_USES = ("roll", "pounce", "hide")
FURNITURE_USES = ("nap", "scratch", "sit", "climb")
SLOTS = ("head", "neck", "face")


class Tuning:
    def __init__(self, path: Path = PATH) -> None:
        self.path = path
        self._mtime = 0.0
        self.d: dict[str, Any] = {}
        self.reload(force=True)

    def reload(self, force: bool = False) -> bool:
        """Re-read the file if it changed. A broken edit keeps the previous numbers."""
        try:
            m = self.path.stat().st_mtime
            if not force and m == self._mtime:
                return False
            d = tomllib.loads(self.path.read_text())
            _check(d)
        except Exception:  # noqa: BLE001
            if force and not self.d:
                raise
            log.warning("pet tuning: couldn't load %s, keeping the previous values", self.path, exc_info=True)
            return False
        self.d, self._mtime = d, m
        return True

    def __getitem__(self, k: str) -> Any:
        return self.d[k]

    # ------------------------------------------------------------ helpers

    @property
    def levels(self) -> list[int]:
        return self.d["xp"]["levels"]

    def item(self, item: str) -> tuple[str, dict] | None:
        """(group, entry) for a shop item (food, toys, furniture, accessories)."""
        for g in ("food", *SHOP_GROUPS):
            if item in self.d[g]:
                return g, self.d[g][item]
        return None

    def catalog(self) -> dict:
        """What the screens show in the Shop: id, name, price, and how each item is used
        (food: fun/xp; toys/furniture: use; accessories: slot)."""
        keep = ("use", "slot", "fun", "xp")
        return {g: [{"id": k, "name": v["name"], "price": int(v["price"]), **{f: v[f] for f in keep if f in v}}
                    for k, v in self.d[g].items()]
                for g in ("food", *SHOP_GROUPS)}


def _check(d: dict) -> None:
    for k in ("needs", "earn", "xp", "unlocks", "food", *SHOP_GROUPS, "laser", "quests", "streak"):
        if k not in d:
            raise ValueError(f"missing [{k}]")
    lv = d["xp"]["levels"]
    if len(lv) != 10 or lv[0] != 0 or any(b <= a for a, b in zip(lv, lv[1:])):
        raise ValueError("xp.levels must be 10 increasing numbers starting at 0")
    if "kibble" not in d["food"]:
        raise ValueError("food.kibble is required")
    for g, field, allowed in (("toys", "use", TOY_USES), ("furniture", "use", FURNITURE_USES),
                              ("accessories", "slot", SLOTS)):
        for k, v in d[g].items():
            if v.get(field) not in allowed:
                raise ValueError(f"{g}.{k}.{field} must be one of {', '.join(allowed)}")
    for g in ("food", *SHOP_GROUPS):
        for k, v in d[g].items():
            if not k.isalnum() or not isinstance(v.get("name"), str) or int(v.get("price", -1)) < 0:
                raise ValueError(f"{g}.{k} needs an alphanumeric id, a name and a price >= 0")
