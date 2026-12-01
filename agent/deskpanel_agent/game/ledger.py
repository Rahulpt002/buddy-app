"""Fish coins. Every payout and purchase is one row keyed by a unique source id (a commit hash,
a print job, "feed:2026-12-01"...), so nothing ever pays twice; daily caps count the day's paid
rows of that kind. The balance is the sum of all rows. Coins are never taken away: the only
negative rows are purchases you make."""
from __future__ import annotations

from dataclasses import dataclass

from ..storage import Store


@dataclass(frozen=True)
class Paid:
    amount: int          # coins actually paid (0 if capped or already paid)
    status: str          # "paid" | "capped" | "duplicate" | "zero"


class Ledger:
    def __init__(self, store: Store) -> None:
        self.store = store
        self.db = store._db  # noqa: SLF001 - same process, same SQLite file

    def pay(self, kind: str, source: str, amount: int, day: str, at_ms: int, note: str = "", daily: int = 0) -> Paid:
        """Pay `amount` for `source` once. With `daily` > 0, at most that many paid rows of `kind`
        per day; a capped event is still recorded (0 coins) so it can't pay later either."""
        amount = max(0, int(amount))
        with self.store._lock:  # noqa: SLF001
            if self.db.execute("SELECT 1 FROM pet_ledger WHERE source = ?", (source,)).fetchone():
                return Paid(0, "duplicate")
            status = "paid" if amount else "zero"
            if amount and daily > 0 and self._count(kind, day) >= daily:
                amount, status = 0, "capped"
            self.db.execute("INSERT INTO pet_ledger(source, kind, amount, day, at, note) VALUES(?,?,?,?,?,?)",
                            (source, kind, amount, day, at_ms, note))
            return Paid(amount, status)

    def spend(self, source: str, price: int, day: str, at_ms: int, note: str = "") -> int:
        """Buy something. Returns the coins still missing (0 = bought). Never goes below zero."""
        price = max(0, int(price))
        with self.store._lock:  # noqa: SLF001
            if self.db.execute("SELECT 1 FROM pet_ledger WHERE source = ?", (source,)).fetchone():
                raise ValueError(f"already recorded: {source}")
            bal = self._balance()
            if bal < price:
                return price - bal
            self.db.execute("INSERT INTO pet_ledger(source, kind, amount, day, at, note) VALUES(?,?,?,?,?,?)",
                            (source, "buy", -price, day, at_ms, note))
            return 0

    def balance(self) -> int:
        with self.store._lock:  # noqa: SLF001
            return self._balance()

    def count(self, kind: str, day: str) -> int:
        with self.store._lock:  # noqa: SLF001
            return self._count(kind, day)

    def has(self, source: str) -> bool:
        return self.db.execute("SELECT 1 FROM pet_ledger WHERE source = ?", (source,)).fetchone() is not None

    def owned(self) -> set[str]:
        """Shop items bought for keeps (source `own:<item>`)."""
        rows = self.db.execute("SELECT source FROM pet_ledger WHERE source LIKE 'own:%'").fetchall()
        return {r[0][4:] for r in rows}

    def _balance(self) -> int:
        return int(self.db.execute("SELECT COALESCE(SUM(amount), 0) FROM pet_ledger").fetchone()[0])

    def _count(self, kind: str, day: str) -> int:
        return int(self.db.execute("SELECT COUNT(*) FROM pet_ledger WHERE kind = ? AND day = ? AND amount > 0",
                                   (kind, day)).fetchone()[0])

    # ------------------------------------------------------------ furniture placement

    def placements(self) -> dict[str, list[dict]]:
        out: dict[str, list[dict]] = {"phone": [], "desk": []}
        for surface, item, page, card, fx in self.db.execute(
                "SELECT surface, item, page, card, fx FROM pet_place ORDER BY surface, item"):
            out.setdefault(surface, []).append({"item": item, "page": page, "card": card, "fx": fx})
        return out

    def place(self, surface: str, item: str, page: str, card: int, fx: float) -> None:
        with self.store._lock:  # noqa: SLF001
            self.db.execute("INSERT OR REPLACE INTO pet_place VALUES(?,?,?,?,?)", (surface, item, page, card, fx))

    def unplace(self, surface: str, item: str) -> None:
        with self.store._lock:  # noqa: SLF001
            self.db.execute("DELETE FROM pet_place WHERE surface = ? AND item = ?", (surface, item))
