"""Write one sample payload per topic (from the mock provider) to shared/fixtures/."""
import asyncio
import json
import tempfile
import time
from pathlib import Path

from deskpanel_agent.collectors.pet import PetCollector
from deskpanel_agent.hub import Hub
from deskpanel_agent.mock import MockProvider
from deskpanel_agent.storage import Store

OUT = Path(__file__).resolve().parents[2] / "shared" / "fixtures"


async def main() -> None:
    hub = Hub()
    p = MockProvider()
    hub.add_provider(p)
    with tempfile.TemporaryDirectory() as d:
        pet = PetCollector(Store(Path(d) / "pet.db"), clock=lambda: 1764580000.0)
        hub.add_provider(pet)
        await hub.start()
        g = pet.brain.game
        g.pay("mock", "fixture", 400, "Test coins")
        g.buy("collar")
        g.buy("bed")
        g.buy("yarn")
        g.wear("collar")
        g.place({"surface": "phone", "item": "bed", "page": "home", "card": 1, "fx": 0.5})
        g.place({"surface": "desk", "item": "bed", "page": "home", "card": 1, "fx": 0.5})
        g.earn("focus", "fixture", "Focus session")
        pet.brain.feed()
        pet.brain.event("stroke", {"first": True})
        pet.push()
        await hub.stop()
        pet.store.close()
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "_meta.json").write_text(json.dumps({"generated_at": int(time.time() * 1000)}) + "\n")
    for topic, frame in hub.latest.items():
        data = json.loads(frame)["data"]
        (OUT / f"{topic}.json").write_text(json.dumps(data, indent=2) + "\n")
        print("wrote", OUT / f"{topic}.json")


if __name__ == "__main__":
    asyncio.run(main())
