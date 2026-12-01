"""`media.beat`: the beat of what's playing on this Mac, so the desk cat can dance to it.

A small Swift helper (native/beat_tap.swift) taps Spotify / Apple Music's own audio with CoreAudio
(macOS 14.2+), finds the tempo and where the beats fall, and prints a few numbers twice a second.
No audio leaves the helper; only bpm / beat time / confidence / loudness reach the phone.

The helper is compiled on this Mac the first time it's needed (Xcode command line tools), into the
agent's home dir, and rebuilt when its source changes. It only runs while a screen wants the topic
(the phone's Music tab). It needs macOS's audio recording permission for the app running the agent
(Remote Trackpad asks once); without it the tap hears silence and the cat just grooves.
"""
from __future__ import annotations

import asyncio
import hashlib
import json
import logging
import platform
import shutil
from pathlib import Path

from ..config import home_dir
from .base import BaseProvider

log = logging.getLogger(__name__)

SOURCE = Path(__file__).resolve().parent.parent / "native" / "beat_tap.swift"
BUNDLES = "com.spotify.client,com.apple.Music"


def mac_supported(version: str | None = None) -> bool:
    """Process taps arrived in macOS 14.2."""
    if version is None:
        if platform.system() != "Darwin":
            return False
        version = platform.mac_ver()[0]
    try:
        parts = [int(x) for x in (version or "0").split(".")[:2]] + [0]
    except ValueError:
        return False
    return (parts[0], parts[1]) >= (14, 2)


def parse_line(line: str) -> dict | None:
    """One helper line -> the topic payload (None to ignore)."""
    try:
        m = json.loads(line)
    except ValueError:
        return None
    if not isinstance(m, dict):
        return None
    t = m.get("t")
    if t == "beat":
        try:
            bpm, anchor = float(m["bpm"]), float(m["anchor_ms"])
            conf, level = float(m.get("conf", 0)), float(m.get("level", 0))
        except (KeyError, TypeError, ValueError):
            return None
        if not 40 <= bpm <= 240:
            return None
        return {"status": "ok", "live": True, "bpm": round(bpm, 1), "anchor_ms": int(anchor),
                "conf": round(max(0.0, min(1.0, conf)), 2), "level": round(max(0.0, min(1.0, level)), 2)}
    if t == "silent":
        return {"status": "ok", "live": False, "why": str(m.get("why") or "quiet")[:40]}
    if t == "error":
        return {"status": "error", "message": f"Can't hear the music: {str(m.get('message') or 'error')[:120]}"}
    return None


class BeatCollector(BaseProvider):
    topics = ("media.beat",)

    def __init__(self, bin_dir: Path | None = None) -> None:
        super().__init__()
        self.bin_dir = bin_dir or home_dir() / "bin"
        self.proc: asyncio.subprocess.Process | None = None

    async def setup(self) -> None:
        if not mac_supported():
            self.publish("media.beat", {"status": "unsupported", "message": "Needs macOS 14.2 or later"})
        else:
            self.publish("media.beat", {"status": "ok", "live": False, "why": "idle"})

    def loops(self) -> list[str]:
        return ["run"] if mac_supported() else []

    async def build(self) -> Path | None:
        """Compile the helper if it's missing or its source changed."""
        exe = self.bin_dir / "beat_tap"
        stamp = self.bin_dir / "beat_tap.sha256"
        digest = hashlib.sha256(SOURCE.read_bytes()).hexdigest()
        if exe.exists() and stamp.exists() and stamp.read_text().strip() == digest:
            return exe
        swiftc = shutil.which("swiftc") or "/usr/bin/xcrun"
        args = [swiftc] if swiftc.endswith("swiftc") else [swiftc, "swiftc"]
        self.bin_dir.mkdir(parents=True, exist_ok=True)
        tmp = exe.with_suffix(".new")
        log.info("beat: compiling the beat helper (once)")
        proc = await asyncio.create_subprocess_exec(*args, "-O", "-o", str(tmp), str(SOURCE),
                                                    stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.STDOUT)
        out, _ = await proc.communicate()
        if proc.returncode != 0 or not tmp.exists():
            log.warning("beat: couldn't compile the helper: %s", out.decode(errors="replace")[-400:])
            return None
        tmp.replace(exe)
        stamp.write_text(digest)
        return exe

    async def run(self) -> None:
        while True:
            while "media.beat" not in self.wanted:
                self.demand.clear()
                await self.demand.wait()
            exe = await self.build()
            if exe is None:
                self.publish("media.beat", {"status": "error", "message": "Couldn't build the beat listener "
                                            "(needs the Xcode command line tools)"})
                await asyncio.sleep(300)
                continue
            await self._listen(exe)
            await asyncio.sleep(2)

    async def _listen(self, exe: Path) -> None:
        self.proc = await asyncio.create_subprocess_exec(
            str(exe), "--bundles", BUNDLES, stdin=asyncio.subprocess.PIPE, stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.DEVNULL)
        stop = asyncio.create_task(self._stop_when_unwanted())
        try:
            assert self.proc.stdout
            async for raw in self.proc.stdout:
                payload = parse_line(raw.decode(errors="replace").strip())
                if payload:
                    self.publish("media.beat", payload)
        finally:
            stop.cancel()
            await self._kill()
            self.publish("media.beat", {"status": "ok", "live": False, "why": "idle"})

    async def _stop_when_unwanted(self) -> None:
        while "media.beat" in self.wanted:
            self.demand.clear()
            await self.demand.wait()
        await self._kill()

    async def _kill(self) -> None:
        p, self.proc = self.proc, None
        if p is None or p.returncode is not None:
            return
        try:
            if p.stdin:
                p.stdin.close()  # the helper stops cleanly (and removes its tap) when stdin closes
            await asyncio.wait_for(p.wait(), 3)
        except (asyncio.TimeoutError, ProcessLookupError):
            p.kill()

    async def stop(self) -> None:
        await self._kill()
        await super().stop()
