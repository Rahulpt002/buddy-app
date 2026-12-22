"""`headphones` topic: noise control and battery for Sony headphones connected to the Mac.

Sony has no public API; this speaks the "MDR v2" control protocol the Sony app uses, over the
headset's own RFCOMM service (UUID 956C7B26-D49A-4BA8-B03F-B17D393CB6E2). Layout and command
codes follow the open-source Gadgetbridge / SonyHeadphonesClient work, as verified live on the
WH-1000XM6 by the MIT-licensed "hush" project (github.com/ismoilovdevml/hush).

Safety: only the commands in ALLOWED ever reach the headphones (read model/firmware, read
battery, read and set the noise-control mode). Opcodes that reboot, power off, factory-reset or
touch firmware are refused in `permits()` whatever the rest of the code does. Switching modes
keeps the headset's current ambient level and voice-focus setting (read back first).

macOS needs Bluetooth permission for the app that runs the agent (Remote Trackpad): without it
opening the channel fails and the topic says how to allow it.
"""
from __future__ import annotations

import asyncio
import concurrent.futures
import logging
import platform
import re
import threading
import time
from dataclasses import dataclass

from ..hub import ActionError, Progress
from .base import BaseProvider

log = logging.getLogger(__name__)

START, END, ESC = 0x3E, 0x3C, 0x3D
ACK, CMD = 0x01, 0x0C
SONY_UUID = "956c7b26-d49a-4ba8-b03f-b17d393cb6e2"
NAME_RE = re.compile(r"WH-1000XM|WF-1000XM|WF-|WI-|LinkBuds|ULT WEAR|WH-ULT|WH-CH")

# Opcodes we may send. 0x04 model/firmware, 0x22 battery, 0x66 / 0x68 noise control get / set.
ALLOWED = {0x04, 0x22, 0x66, 0x68}
# Never sent: 0x98 reboot, 0x24 power off, 0x2D firmware transfer, 0xC4 json, 0xF8/0xFC
# system params (they include factory reset).
FORBIDDEN = {0x98, 0x24, 0x2D, 0xC4, 0xF8, 0xFC}
AMBIENT_TYPES = (0x19, 0x17, 0x15)  # the XM6 answers 0x19; older models 0x17 / 0x15
MODES = ("nc", "ambient", "off")


def permits(payload: bytes | list[int]) -> bool:
    return bool(payload) and payload[0] in ALLOWED and payload[0] not in FORBIDDEN


# ------------------------------------------------------------------ wire format (pure)

def encode(data_type: int, seq: int, payload: bytes | list[int]) -> bytes:
    """0x3E | type | seq | len (4B BE) | payload | checksum | 0x3C, with 0x3C/3D/3E escaped."""
    n = len(payload)
    body = [data_type, seq, n >> 24 & 255, n >> 16 & 255, n >> 8 & 255, n & 255, *payload]
    body.append(sum(body) & 255)
    out = [START]
    for b in body:
        out += [ESC, b & 0xEF] if b in (START, END, ESC) else [b]
    out.append(END)
    return bytes(out)


@dataclass(frozen=True)
class Frame:
    data_type: int
    seq: int
    payload: bytes

    @property
    def opcode(self) -> int:
        return self.payload[0] if self.payload else -1


def decode(buf: bytearray) -> list[Frame]:
    """Takes every complete, valid frame out of `buf` (in place); keeps a partial tail."""
    frames: list[Frame] = []
    while True:
        try:
            s = buf.index(START)
        except ValueError:
            buf.clear()
            return frames
        try:
            e = buf.index(END, s + 1)
        except ValueError:
            del buf[:s]
            return frames
        raw, body, i = buf[s + 1:e], [], 0
        del buf[:e + 1]
        while i < len(raw):
            if raw[i] == ESC and i + 1 < len(raw):
                body.append(raw[i + 1] | 0x10)
                i += 2
            else:
                body.append(raw[i])
                i += 1
        if len(body) < 7 or sum(body[:-1]) & 255 != body[-1]:
            continue
        n = body[2] << 24 | body[3] << 16 | body[4] << 8 | body[5]
        if n != len(body) - 7:
            continue
        frames.append(Frame(body[0], body[1], bytes(body[6:6 + n])))


@dataclass(frozen=True)
class Ambient:
    mode: str  # nc | ambient | off
    voice: bool  # focus on voice
    level: int  # ambient level 0..20
    raw_type: int


def parse_ambient(p: bytes) -> Ambient | None:
    """0x67 reply / 0x69 notification: [op, type, 0x01, on, ambient, voice, level, ...]."""
    if len(p) < 7 or p[0] not in (0x67, 0x69):
        return None
    mode = "off" if p[3] == 0 else ("ambient" if p[4] == 1 else "nc")
    return Ambient(mode, p[5] == 1, min(p[6], 20), p[1])


def ambient_set(type_: int, mode: str, voice: bool, level: int) -> list[int]:
    return [0x68, type_, 0x01, 0 if mode == "off" else 1, 1 if mode == "ambient" else 0,
            1 if voice else 0, max(0, min(20, level))]


def parse_battery(p: bytes) -> tuple[int, bool] | None:
    """0x23 reply: [0x23, type, pct, charging]."""
    if len(p) < 4 or p[0] != 0x23:
        return None
    return min(p[2], 100), p[3] == 1


# ------------------------------------------------------------------ Bluetooth link (macOS)

class LinkError(Exception):
    pass


def find_headset() -> tuple[str, str] | None:
    """(name, address) of a connected Sony headset, if any."""
    import IOBluetooth  # noqa: PLC0415

    for d in IOBluetooth.IOBluetoothDevice.pairedDevices() or []:
        name = d.name() or ""
        if NAME_RE.search(name) and d.isConnected():
            return name, d.addressString()
    return None


async def find_headset_fresh() -> tuple[str, str] | None:
    """The same question, asked by a short-lived child process.

    An agent that has been running for days can keep answering "not connected" after the
    headphones come back (seen after a weekend of the Mac sleeping: this process's view of
    Bluetooth had gone stale, while a new process saw them at once)."""
    import json  # noqa: PLC0415
    import sys  # noqa: PLC0415

    from .base import run_cmd  # noqa: PLC0415

    rc, out = await run_cmd(sys.executable, "-m", "deskpanel_agent.sony_helper", "--find", timeout=15)
    if rc != 0:
        return None
    try:
        found = json.loads(out.strip().splitlines()[-1])
    except (ValueError, IndexError):
        return None
    if isinstance(found, list) and len(found) == 2 and all(isinstance(x, str) for x in found):
        return found[0], found[1]
    return None


FRESH_EVERY_S = 30  # how often a child process is asked, while this one sees no headphones


class SonyLink:
    """The headset's control channel, run by `deskpanel_agent.sony_helper` in a child process
    (IOBluetooth needs a main run loop, which the agent's asyncio main thread doesn't run).
    Same interface as before: `opened` / `request()` futures, `alive`, `close()`."""

    def __init__(self, address: str, on_notify) -> None:  # noqa: ANN001
        self.address = address
        self.on_notify = on_notify
        self.opened: concurrent.futures.Future = concurrent.futures.Future()
        self._waiting: dict[int, concurrent.futures.Future] = {}
        self._lock = threading.Lock()
        self._id = 0
        self._proc = None
        self.alive = False

    def start(self) -> None:
        import subprocess  # noqa: PLC0415
        import sys  # noqa: PLC0415

        self._proc = subprocess.Popen(  # noqa: S603
            [sys.executable, "-m", "deskpanel_agent.sony_helper", self.address],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, bufsize=1)
        threading.Thread(target=self._read, name="sony-link", daemon=True).start()

    def _read(self) -> None:
        import json  # noqa: PLC0415

        assert self._proc and self._proc.stdout
        try:
            for line in self._proc.stdout:
                try:
                    m = json.loads(line)
                except ValueError:
                    continue
                t = m.get("t")
                if t == "open":
                    self.alive = True
                    if not self.opened.done():
                        self.opened.set_result(True)
                elif t == "error" and not self.opened.done():
                    self.opened.set_exception(LinkError(m.get("message", "failed")))
                elif t == "res":
                    with self._lock:
                        f = self._waiting.pop(m.get("id"), None)
                    if f and not f.done():
                        if "payload" in m:
                            f.set_result(bytes(m["payload"]))
                        else:
                            f.set_exception(LinkError(m.get("error", "failed")))
                elif t == "notify":
                    try:
                        self.on_notify(bytes(m.get("payload") or []))
                    except Exception:  # noqa: BLE001
                        log.debug("notify handler failed", exc_info=True)
        finally:
            self.alive = False
            if not self.opened.done():
                self.opened.set_exception(LinkError("helper exited"))
            with self._lock:
                waiting, self._waiting = self._waiting, {}
            for f in waiting.values():
                if not f.done():
                    f.set_exception(LinkError("disconnected"))

    def request(self, payload: list[int], expect: int, timeout: float = 2.5) -> concurrent.futures.Future:
        import json  # noqa: PLC0415

        f: concurrent.futures.Future = concurrent.futures.Future()
        if not permits(payload):
            f.set_exception(LinkError(f"refused opcode {payload[0]:#04x}"))
            return f
        if not self._proc or not self.alive or not self._proc.stdin:
            f.set_exception(LinkError("not connected"))
            return f
        with self._lock:
            self._id += 1
            self._waiting[self._id] = f
            msg = {"id": self._id, "payload": list(payload), "expect": expect, "timeout": timeout}
        try:
            self._proc.stdin.write(json.dumps(msg) + "\n")
            self._proc.stdin.flush()
        except OSError as e:
            f.set_exception(LinkError(str(e)))
        return f

    def close(self) -> None:
        if self._proc and self._proc.poll() is None:
            try:
                self._proc.stdin.close()  # the helper closes the channel and exits
                self._proc.wait(timeout=3)
            except Exception:  # noqa: BLE001
                self._proc.kill()


# ------------------------------------------------------------------ provider

def _bluetooth_allowed() -> bool:
    """macOS Bluetooth permission for this process (via the app that launched it)."""
    try:
        import CoreBluetooth  # noqa: PLC0415

        return CoreBluetooth.CBManager.authorization() == 3  # CBManagerAuthorizationAllowedAlways
    except Exception:  # noqa: BLE001
        return True  # can't tell: don't blame permissions

PERMISSION_HINT = ("macOS hasn't allowed Bluetooth for Remote Trackpad (which runs the agent). "
                   "System Settings → Privacy & Security → Bluetooth → turn on Remote Trackpad.")


class HeadphonesCollector(BaseProvider):
    topics = ("headphones",)

    def __init__(self) -> None:
        super().__init__()
        self.mac = platform.system() == "Darwin"
        self.link: SonyLink | None = None
        self.name: str | None = None
        self.mode: Ambient | None = None
        self.ambient_type: int | None = None
        self.battery: tuple[int, bool] | None = None
        self.firmware: str | None = None
        self.error: str | None = None
        self.actions = {"headphones.mode": self._set_mode}
        self._loop: asyncio.AbstractEventLoop | None = None
        self._busy = asyncio.Lock()
        self._fresh_at = float("-inf")

    async def _locate(self) -> tuple[str, str] | None:
        """The connected headset, if any. This process's own answer is believed when it says
        yes. When it says no: an open control channel is the better witness, and otherwise a
        fresh process is asked now and then, because a long-running one can miss a reconnect."""
        found = await asyncio.to_thread(find_headset)
        if found:
            return found
        if self.link and self.link.alive and self.name:
            return self.name, self.link.address
        if time.monotonic() - self._fresh_at >= FRESH_EVERY_S:
            self._fresh_at = time.monotonic()
            found = await find_headset_fresh()
            if found:
                log.info("headphones: found by a fresh look (this process had lost track of Bluetooth)")
        return found

    async def setup(self) -> None:
        self._loop = asyncio.get_running_loop()
        if not self.mac:
            self.publish("headphones", {"status": "unsupported", "message": "Headphone control needs a Mac."})
        else:
            self._pub()

    def _pub(self) -> None:
        if self.error:
            self.publish("headphones", {"status": "error", "message": self.error, "name": self.name})
            return
        self.publish("headphones", {
            "status": "ok", "connected": bool(self.link and self.link.alive), "name": self.name,
            "mode": self.mode.mode if self.mode else None,
            "battery": self.battery[0] if self.battery else None,
            "charging": self.battery[1] if self.battery else False,
            "firmware": self.firmware,
        })

    def _notify(self, payload: bytes) -> None:  # link thread
        amb = parse_ambient(payload)
        bat = parse_battery(payload) if payload and payload[0] == 0x23 else None
        if (amb or bat) and self._loop:
            self._loop.call_soon_threadsafe(self._apply, amb, bat)

    def _apply(self, amb: Ambient | None, bat: tuple[int, bool] | None) -> None:
        if amb:
            self.mode = amb
        if bat:
            self.battery = bat
        self._pub()

    async def _ask(self, payload: list[int], expect: int, timeout: float = 2.5) -> bytes | None:
        if not self.link or not self.link.alive:
            return None
        try:
            return await asyncio.wait_for(asyncio.wrap_future(self.link.request(payload, expect, timeout)), timeout + 1)
        except (LinkError, asyncio.TimeoutError):
            return None

    async def _read_mode(self) -> None:
        for t in ([self.ambient_type] if self.ambient_type else AMBIENT_TYPES):
            amb = parse_ambient(await self._ask([0x66, t], 0x67) or b"")
            if amb:
                self.ambient_type, self.mode = t, amb
                return

    async def _read_battery(self) -> None:
        b = parse_battery(await self._ask([0x22, 0x00], 0x23) or b"")
        if b:
            self.battery = b

    async def _open(self, name: str, address: str) -> bool:
        link = SonyLink(address, self._notify)
        link.start()
        try:
            await asyncio.wait_for(asyncio.wrap_future(link.opened), 10)
        except (LinkError, asyncio.TimeoutError, Exception) as e:  # noqa: BLE001
            link.close()
            msg = str(e)
            log.info("headphones: can't open the control channel (%s)", msg)
            self.error = PERMISSION_HINT if not _bluetooth_allowed() else (
                f"Can't reach the {name} controls yet. If Sony's app is open on a phone, close it; "
                "otherwise turn the headphones off and on.")
            return False
        self.link, self.name, self.error = link, name, None
        info = await self._ask([0x04, 0x02], 0x05)
        self.firmware = info[3:].decode("utf-8", "replace") if info and len(info) > 3 else None
        await self._read_battery()
        await self._read_mode()
        log.info("headphones: connected to %s (firmware %s, mode %s)", name, self.firmware,
                 self.mode.mode if self.mode else "?")
        return True

    async def run(self) -> None:
        if not self.mac:
            return
        backoff, last_poll = 5.0, 0.0
        while True:
            found = await self._locate()
            if not found:
                if self.link:
                    self.link.close()
                self.link, self.mode, self.battery, self.error = None, None, None, None
                self.name = None
                self._pub()
                await asyncio.sleep(5)
                continue
            name, address = found
            if not self.link or not self.link.alive:
                async with self._busy:
                    ok = await self._open(name, address)
                self._pub()
                if not ok:
                    await asyncio.sleep(backoff)
                    backoff = min(backoff * 2, 30)
                    continue
                backoff, last_poll = 5.0, time.monotonic()
            elif time.monotonic() - last_poll > 60:  # battery drifts; the mode arrives as notifications
                async with self._busy:
                    await self._read_battery()
                last_poll = time.monotonic()
                self._pub()
            await asyncio.sleep(3)

    async def _set_mode(self, params: dict, progress: Progress) -> dict:
        mode = params.get("mode")
        if mode not in MODES:
            raise ActionError("bad_request", "mode must be nc, ambient or off")
        if not self.link or not self.link.alive:
            raise ActionError("failed", self.error or "Headphones aren't connected to the Mac")
        async with self._busy:
            await self._read_mode()  # keep the current ambient level and voice focus
            cur = self.mode or Ambient("off", False, 20, self.ambient_type or AMBIENT_TYPES[0])
            reply = await self._ask(ambient_set(self.ambient_type or AMBIENT_TYPES[0], mode, cur.voice, cur.level), 0x69)
            amb = parse_ambient(reply or b"")
            if not amb:
                await self._read_mode()
                amb = self.mode
            if not amb or amb.mode != mode:
                raise ActionError("failed", "The headphones didn't switch")
            self.mode = amb
        self._pub()
        return {"mode": amb.mode}
