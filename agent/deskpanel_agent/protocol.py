"""Typed protocol models. Source of truth for shared/protocol.md and shared/fixtures."""
from __future__ import annotations

from typing import Literal

from pydantic import BaseModel, ConfigDict, Field

TOPICS = (
    "system",
    "network",
    "claude",
    "media",
    "media.art",
    "hotspot",
    "house",
    "slack",
    "github",
    "gitlab",
    "shortcuts",
    "calendar",
    "zoho",
    "headphones",
    "pet",
    "media.beat",
    "claude.ask",
)

ACTIONS = (
    "media.play_pause",
    "media.next",
    "media.prev",
    "media.seek",
    "shortcut.run",
    "speedtest.run",
    "slack.read",
    "slack.open",
    "mouse.setup",
    "volume.set",
    "mouse.displays",
    "headphones.mode",
    "pet.feed",
    "pet.treat",
    "pet.ate",
    "pet.event",
    "pet.mood",
    "pet.nap",
    "pet.settings",
    "pet.buy",
    "pet.wear",
    "pet.place",
    "pet.unplace",
    "pet.earn",
    "pet.gift.claim",
    "pet.highfive",
    "pet.game.start",
    "pet.game.finish",
    "pet.debug",
    "claude.answer",
    "zoho.start",
    "zoho.toggle",
    "zoho.stop",
    "zoho.ticket",
    "zoho.status",
    "zoho.sync",
    "zoho.open",
)

Status = Literal["ok", "unconfigured", "error", "unsupported", "starting"]


class M(BaseModel):
    model_config = ConfigDict(extra="ignore")


class TopicData(M):
    status: Status = "ok"
    message: str | None = None


# ------------------------------------------------------------------ client frames


class ClientInfo(M):
    name: str = "unknown"
    platform: str = "unknown"
    app_version: str = "0"


class Hello(M):
    t: Literal["hello"]
    proto: int
    token: str | None = None
    client: ClientInfo = Field(default_factory=ClientInfo)


class Sub(M):
    t: Literal["sub"]
    topics: list[str]


class Req(M):
    t: Literal["req"]
    id: str = Field(min_length=1, max_length=64)
    action: str
    params: dict = Field(default_factory=dict)


# ------------------------------------------------------------------ topics


class Cpu(M):
    pct: float
    model: str
    cores: int | None = None
    threads: int | None = None
    temp_c: float | None = None


class Gpu(M):
    available: bool
    pct: float | None = None
    temp_c: float | None = None
    model: str | None = None
    vram_used: int | None = None
    vram_total: int | None = None
    vram_label: str = "VRAM"  # "GPU MEM" on Apple Silicon (unified memory)


class Ram(M):
    used: int
    total: int


class Disk(M):
    pct: float


class NetRate(M):
    down_bps: float
    up_bps: float


class SysHistory(M):
    interval_ms: int = 1000
    cpu: list[float]
    gpu: list[float | None]
    down: list[float] = Field(default_factory=list)  # bytes/sec
    up: list[float] = Field(default_factory=list)


class SystemData(TopicData):
    cpu: Cpu
    gpu: Gpu
    ram: Ram
    disk: Disk
    net: NetRate
    history: SysHistory


class LatencyHistory(M):
    interval_ms: int = 1000
    ms: list[float | None]


class Latency(M):
    target: str
    method: Literal["tcp", "icmp"] = "tcp"
    ms: float | None
    jitter_ms: float | None
    loss_pct: float
    history: LatencyHistory


class Usage(M):
    today: int
    month: int


class SpeedResult(M):
    down_bps: float
    up_bps: float
    ping_ms: float
    at: int


class SpeedProgress(M):
    phase: Literal["ping", "download", "upload"]
    pct: float
    down_bps: float | None = None
    up_bps: float | None = None


class Speedtest(M):
    state: Literal["idle", "running"] = "idle"
    last: SpeedResult | None = None
    progress: SpeedProgress | None = None


class NetworkData(TopicData):
    latency: Latency
    online: bool
    online_since: int | None
    last_drop: int | None
    usage: Usage
    speedtest: Speedtest


class LimitWindow(M):
    used_pct: float
    resets_at: int | None
    expired: bool = False


class Limits(M):
    source: str = "statusline"
    updated_at: int
    five_hour: LimitWindow | None = None
    seven_day: LimitWindow | None = None


class ClaudeToday(M):
    tokens: int
    output_tokens: int
    messages: int
    last_hour_tokens: int


class ClaudeDay(M):
    date: str  # YYYY-MM-DD, laptop local time
    tokens: int


class ModelUsage(M):
    family: str
    model: str
    tokens: int


class ClaudeData(TopicData):
    limits: Limits | None = None
    today: ClaudeToday
    days: list[ClaudeDay]
    models_today: list[ModelUsage]


class MediaCan(M):
    play_pause: bool = True
    next: bool = True
    prev: bool = True
    seek: bool = True


class MediaOutput(M):
    name: str  # "WH-1000XM6", "MacBook Air Speakers", "Another device"
    kind: str  # bluetooth | builtin | usb | display | airplay | other | remote


class MediaData(TopicData):
    playing: bool = False
    source: str | None = None
    title: str | None = None
    artist: str | None = None
    album: str | None = None
    duration_ms: int | None = None
    position_ms: int | None = None
    position_at: int | None = None
    rate: float = 1.0
    art_id: str | None = None
    can: MediaCan = Field(default_factory=MediaCan)
    output: MediaOutput | None = None  # where it's heard; kind "remote" = not on this Mac


class MediaArt(TopicData):
    art_id: str | None
    mime: str = "image/jpeg"
    b64: str | None = None


# --- printer: not a topic any more (the Printer page became Hotspot); the Bambu
# collector under collectors/printer/ still builds these, so they stay.
class PrinterJob(M):
    name: str | None = None
    progress_pct: float = 0.0
    remaining_min: int | None = None
    layer: int | None = None
    total_layers: int | None = None
    speed: str | None = None


class PrinterTemps(M):
    nozzle: float | None = None
    nozzle_target: float | None = None
    bed: float | None = None
    bed_target: float | None = None
    chamber: float | None = None


class AmsSlot(M):
    slot: int
    type: str | None = None
    color: str | None = None
    name: str | None = None
    active: bool = False


class PrinterData(TopicData):
    kind: str = "bambu"
    name: str
    model: str | None = None
    state: Literal["printing", "idle", "paused", "finished", "error", "offline"]
    job: PrinterJob | None = None
    temps: PrinterTemps = Field(default_factory=PrinterTemps)
    ams: list[AmsSlot] = Field(default_factory=list)
    error: str | None = None


Grade = Literal["excellent", "good", "fair", "poor"]


class HotspotEvent(M):
    ts: int                                   # epoch ms
    kind: str                                 # Hotspot Monitor EventKind, e.g. "connectivity"
    severity: Literal["info", "warning", "critical"] = "info"
    message: str


class HotspotData(TopicData):
    """The Hotspot Monitor Overview for one phone (read from its Server)."""
    name: str | None = None                   # the phone's name on the Server
    model: str | None = None                  # "samsung SM-M526B · Android 14"
    online: bool = False                      # phone connected to the Server
    last_seen: int | None = None              # epoch ms
    updated: int | None = None                # newest telemetry, epoch ms
    # internet on the phone
    internet: bool | None = None
    down_since: int | None = None             # epoch ms, while the internet is down
    net_type: str | None = None               # "4G LTE", "5G NSA", ...
    band: str | None = None                   # "B40", "n78"
    operator: str | None = None
    # signal
    score: float | None = None                # 0..100
    grade: Grade | None = None
    rsrp: float | None = None                 # dBm
    sinr: float | None = None                 # dB
    rsrq: float | None = None                 # dB
    # speed now
    rx_bps: float | None = None
    tx_bps: float | None = None
    ping_ms: float | None = None
    loss_pct: float | None = None
    jitter_ms: float | None = None
    # sharing
    tether_on: bool | None = None             # USB tethering or Wi-Fi hotspot on
    clients: int | None = None
    # battery
    battery_pct: float | None = None
    current_ma: float | None = None           # + charging, - draining
    charge_status: str | None = None          # "charging", "discharging", "full", "not charging"
    plug: str | None = None
    charge_note: str | None = None            # "charging paused (heat)", "limit 80%"
    low_battery: bool = False
    # heat
    battery_c: float | None = None
    cpu_c: float | None = None
    modem_c: float | None = None
    thermal: str | None = None                # "None", "Light", ... "Shutdown"
    heat: Literal["ok", "warm", "hot"] = "ok"  # battery vs the phone's warn / stop-charge limits
    radio_resting: bool = False
    # data
    cycle_used: float | None = None           # bytes this billing cycle
    quota: float | None = None                # bytes, null = no quota set
    today_used: float | None = None
    cycle_start: str | None = None            # ISO date
    # uptime
    uptime_s: float | None = None
    agent_uptime_s: float | None = None
    boot_count: int | None = None
    boot_reason: str | None = None
    events: list[HotspotEvent] = Field(default_factory=list)  # newest first, at most 8
    session_expires: int | None = None        # epoch ms: DeskPanel's sign-in to the Server


class HouseBattery(M):
    """A battery at home. While it doesn't report, these are the last known values."""
    pct: float | None = None
    volts: float | None = None
    state: Literal["charging", "battery", "full", "steady"] | None = None
    eta_min: int | None = None                # minutes until full (charging) or empty (battery)


class HouseDownload(M):
    name: str
    state: Literal["downloading", "waiting", "paused", "checking"] = "waiting"
    pct: float = 0
    size: int = 0                             # bytes
    left: int = 0                             # bytes
    down_bps: float = 0
    eta_s: int | None = None


class HouseNode(M):
    """One phone running Homeflix. While it's offline, everything but `online` is the last known."""
    name: str
    model: str | None = None
    online: bool = False
    last_seen: int | None = None              # epoch ms
    problem: str | None = None                # why it can't be read although it answers
    jellyfin: bool | None = None
    downloader: bool | None = None
    tailscale: bool | None = None
    temp_c: float | None = None
    battery_pct: float | None = None
    charging: bool | None = None              # on a charger
    down_bps: float | None = None
    up_bps: float | None = None
    net_of: Literal["phone", "downloads"] = "phone"  # what the speed covers
    storage_total: int | None = None
    storage_free: int | None = None
    films: int | None = None
    media_bytes: int | None = None
    uptime_s: int | None = None
    downloads: list[HouseDownload] = Field(default_factory=list)  # unfinished ones, running first


class HouseData(TopicData):
    """The House page: the router's battery, the LED bulb's battery, and Homeflix."""
    power_set: bool = False                   # a battery page is configured
    power_online: bool = False                # the battery monitor at home is reporting
    power_at: int | None = None               # its last reading, epoch ms
    mains: bool | None = None                 # mains power at home (last known while offline)
    cut_since: int | None = None              # epoch ms, while the power is out
    cuts_month: int | None = None
    pack: HouseBattery | None = None          # the Wi-Fi (router) battery
    bulb: HouseBattery | None = None          # the LED bulb's own battery
    nodes: list[HouseNode] = Field(default_factory=list)  # as configured, the main one first


class SlackMsg(M):
    id: str                 # "<channel_id>:<ts>"
    ts: int                 # epoch ms
    channel_id: str
    channel: str            # "#general", or the person / people for DMs
    kind: Literal["dm", "group", "mention"]
    sender: str
    sender_color: str       # stable per-person colour, "#RRGGBB"
    text: str               # plain text: mentions/links resolved, at most ~400 chars
    thread: bool = False    # a reply inside a thread
    unread: bool = True


class SlackData(TopicData):
    team: str | None = None
    user: str | None = None
    unread: int = 0
    messages: list[SlackMsg] = Field(default_factory=list)  # newest first


class ContribDay(M):
    date: str
    count: int
    level: int


class GithubYear(M):
    total: int
    commits: int
    private: int
    issues: int
    prs: int = 0
    reviews: int = 0
    weeks: list[list[ContribDay]]


class BestDay(M):
    date: str
    count: int


class Streak(M):
    current: int
    longest: int
    best_day: BestDay | None


class Week(M):
    this: list[int | None]  # Sun..Sat, None for future days
    last: list[int]
    this_total: int
    delta: int


class RepoCount(M):
    name: str
    count: int


class GithubData(TopicData):
    user: str | None = None
    fetched_at: int | None = None
    year: GithubYear | None = None
    streak: Streak | None = None
    week: Week | None = None
    top_repos: list[RepoCount] = Field(default_factory=list)


class TileState(M):
    active: bool = False
    detail: str | None = None


class Tile(M):
    id: str
    label: str
    icon: str
    color: str | None = None
    state: TileState = Field(default_factory=TileState)


class ShortcutsData(TopicData):
    tiles: list[Tile]
    volume_pct: int | None = None


class CalEvent(M):
    id: str
    title: str
    start: int
    end: int
    all_day: bool = False
    location: str | None = None
    calendar: str | None = None
    color: str | None = None


class CalendarData(TopicData):
    events: list[CalEvent] = Field(default_factory=list)


class ZohoTicket(M):
    id: str                       # opaque; what zoho.start takes
    key: str                      # what people call it: "#4821"
    title: str
    project: str | None = None
    priority: Literal["high", "medium", "low"] | None = None
    status: Literal["todo", "progress"] = "todo"
    status_name: str | None = None  # what Zoho calls it: "To do", "In progress"
    type: str | None = None       # Story, Task, Bug
    sprint: str | None = None     # the sprint it is in, or "Backlog"
    due: str | None = None        # local date, "2026-11-20"
    est_min: int | None = None
    logged_min: int = 0           # all time, without the running timer
    today_min: int = 0            # today, without the running timer
    color: str | None = None      # its colour on the day's timeline


class ZohoTimer(M):
    ticket_id: str
    running: bool
    elapsed_ms: int               # at `at`; it keeps counting from there while running
    at: int


class ZohoBlock(M):
    start: int
    end: int
    ticket_id: str | None = None  # None = a break


class ZohoData(TopicData):
    check_in: int | None = None   # today's attendance check-in (first punch in)
    # Time punched in today, from attendance: `office_ms` at `office_at`, still counting while
    # `office_in`. None = no attendance source: the time since check_in is shown instead.
    office_ms: int | None = None
    office_at: int | None = None
    office_in: bool = True
    target_min: int = 480         # hours to log in a day
    shift_min: int = 540          # a full day in the office
    break_min: int = 0
    timer: ZohoTimer | None = None
    tickets: list[ZohoTicket] = Field(default_factory=list)
    other_today_min: int = 0      # logged today on tickets that aren't in the list (closed ones)
    syncing: str | None = None    # what is being read from Zoho right now (a project's name); None = idle
    synced_at: int | None = None  # when the ticket list was last read in full
    blocks: list[ZohoBlock] = Field(default_factory=list)  # today's logged time, oldest first


class MediaBeat(TopicData):
    """The beat of what's playing on this Mac (the desk cat dances to it). `anchor_ms` is a recent
    beat on the agent's clock; beat k is at anchor_ms + k * 60000 / bpm."""
    live: bool = False
    bpm: float | None = None
    anchor_ms: int | None = None
    conf: float = 0.0
    level: float = 0.0
    why: str | None = None


class AskOption(M):
    label: str
    description: str = ""


class AskQuestion(M):
    question: str
    header: str = ""
    multiSelect: bool = False  # noqa: N815 - Claude Code's own field name
    options: list[AskOption] = Field(default_factory=list)


class AskItem(M):
    id: str
    kind: Literal["permission", "question"]
    session: str = ""
    project: str = ""
    tool: str = ""
    title: str = ""
    summary: str = ""
    detail: str = ""
    questions: list[AskQuestion] = Field(default_factory=list)
    created_at: int = 0
    expires_at: int = 0


class ClaudeAskData(TopicData):
    """Claude Code permission prompts / questions waiting for an answer (newest last)."""
    items: list[AskItem] = Field(default_factory=list)


# ------------------------------------------------------------------ pet

PetMood = Literal["happy", "playful", "content", "hungry", "sleepy", "sad", "angry"]


class PetSettings(M):
    show: bool = True
    follow: bool = True
    climb: bool = True
    focus_nap: bool = True
    music: bool = True
    sound: bool = False
    size: Literal["s", "m", "l"] = "m"
    activity: Literal["calm", "normal", "zoomy"] = "normal"


class PetItem(M):
    id: int
    at: int
    food: str | None = None  # bowls: kibble | tuna | chicken


class PetEvent(M):
    """Something to celebrate once per screen (coins landed, a level-up...)."""
    id: int
    type: Literal["coins", "level", "gift", "quest", "streak"]
    coins: int = 0
    text: str = ""
    at: int = 0
    level: int | None = None
    unlock: str | None = None


class PetPlacement(M):
    item: str
    page: str
    card: int
    fx: float


class PetQuest(M):
    id: str
    text: str
    goal: int
    progress: int
    done: bool


class PetQuests(M):
    day: str = ""
    items: list[PetQuest] = Field(default_factory=list)
    bonus_done: bool = False
    resets_at: int = 0


class PetStreakNext(M):
    days: int
    coins: int


class PetStreak(M):
    days: int = 0
    today_fed: bool = False
    today_played: bool = False
    next: PetStreakNext | None = None


class PetLaser(M):
    best: int = 0
    paid_today: int = 0
    paid_max: int = 3
    can_start: bool = True
    why: Literal["asleep", "sulking", "tired"] | None = None


class PetShopItem(M):
    id: str
    name: str
    price: int
    use: str | None = None    # toys: roll | pounce | hide; furniture: nap | scratch | sit | climb
    slot: str | None = None   # accessories: head | neck | face
    fun: int | None = None    # food
    xp: int | None = None     # food


class PetDiary(M):
    at: int
    text: str


class PetData(TopicData):
    """The desk cat. Needs live on the agent (real time) so every screen shows the same cat;
    where it walks is up to each screen."""
    name: str = "Mochi"
    settings: PetSettings = Field(default_factory=PetSettings)
    hunger: float = 26.0
    energy: float = 82.0
    fun: float = 64.0
    bond: float = 46.0
    annoy: float = 0.0
    mood: PetMood = "content"
    asleep: bool = False
    happy_until: int = 0
    last_touch: int = 0
    beg_since: int = 0
    level: int = 5
    bond_name: str = "Friendly"
    bowl: PetItem | None = None
    treats: list[PetItem] = Field(default_factory=list)
    diary: list[PetDiary] = Field(default_factory=list)
    # the game (game/*.py; numbers in game/tuning.toml)
    coins: int = 0
    xp: int = 0
    level_xp: int = 0
    next_xp: int | None = None
    unlocked: list[str] = Field(default_factory=list)
    owned: list[str] = Field(default_factory=list)
    wearing: str | None = None
    placements: dict[str, list[PetPlacement]] = Field(default_factory=dict)
    gift_ready: Literal["daily", "golden"] | None = None
    streak: PetStreak = Field(default_factory=PetStreak)
    quests: PetQuests = Field(default_factory=PetQuests)
    laser: PetLaser = Field(default_factory=PetLaser)
    events: list[PetEvent] = Field(default_factory=list)
    catalog: dict[str, list[PetShopItem]] = Field(default_factory=dict)
    rules: dict = Field(default_factory=dict)
    debug: bool = False


TOPIC_MODELS: dict[str, type[M]] = {
    "system": SystemData,
    "network": NetworkData,
    "claude": ClaudeData,
    "media": MediaData,
    "media.art": MediaArt,
    "hotspot": HotspotData,
    "house": HouseData,
    "slack": SlackData,
    "github": GithubData,
    "gitlab": GithubData,  # same shape: the phone shows either with one layout
    "shortcuts": ShortcutsData,
    "calendar": CalendarData,
    "zoho": ZohoData,
    "pet": PetData,
    "media.beat": MediaBeat,
    "claude.ask": ClaudeAskData,
}
