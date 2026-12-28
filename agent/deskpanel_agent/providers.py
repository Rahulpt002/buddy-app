"""Real data providers. Each integration is optional: an unconfigured or failing one
publishes a friendly status instead of data, so the phone shows a setup/empty state and
the agent keeps running."""
from __future__ import annotations

from .collectors.beat import BeatCollector
from .collectors.calendar_ics import IcsCalendarCollector
from .collectors.claude import ClaudeCollector
from .collectors.claude_ask import ClaudeAskCollector
from .collectors.github import GithubCollector
from .collectors.hotspot import HotspotCollector
from .collectors.house import HouseCollector
from .collectors.gitlab import GitlabCollector
from .collectors.headphones import HeadphonesCollector
from .collectors.media import MediaCollector
from .collectors.network import NetworkCollector
from .collectors.pet import PetCollector
from .collectors.shortcuts import ShortcutsCollector
from .collectors.slack import SlackCollector
from .collectors.system import SystemCollector
from .collectors.zoho import ZohoCollector
from .config import Config
from .mouse_share import MouseShare
from .storage import Store

def build_providers(cfg: Config, store: Store | None = None) -> list:
    store = store or Store()
    pet = PetCollector(store)  # the desk pet; real work pays it fish coins
    extra = []
    b = cfg.bambu
    if b.host and b.serial and b.access_code:  # only for "3D print finished" coins (no page any more)
        from .collectors.printer.collector import PrinterCollector

        extra.append(PrinterCollector(b, on_finished=lambda job, name: pet.earn("print", job, f"3D print finished: {name}")))
    return [
        SystemCollector(),
        ClaudeCollector(cfg=cfg.claude),
        ClaudeAskCollector(),
        NetworkCollector(store, cfg.network.ping_host, cfg.network.ping_port),
        MediaCollector(),
        BeatCollector(),
        HeadphonesCollector(),
        pet,
        ShortcutsCollector(store, cfg.shortcuts.custom),
        GithubCollector(store, cfg.github, earn=pet.earn),
        GitlabCollector(store, cfg.gitlab),
        SlackCollector(store, cfg.slack),
        IcsCalendarCollector(cfg.calendar.ics_urls),
        ZohoCollector(store, cfg.zoho, cfg.csap),
        HotspotCollector(store, cfg.hotspot),
        HouseCollector(store, cfg.house),
        MouseShare(),
        *extra,
    ]
