"""Where the laptop's music is coming out (macOS, CoreAudio, no permissions needed).

- The default output device's name and transport (Bluetooth headphones, built-in speakers, a
  display, USB, AirPlay...).
- Which apps are producing sound right now (CoreAudio process objects, macOS 14.2+). If the
  player says "playing" but isn't producing sound on the Mac, it's playing somewhere else:
  Spotify Connect on a phone/speaker, or Music over AirPlay. The Mac can't learn that device's
  name (only Spotify's web API can), so it's reported as "Another device".
"""
from __future__ import annotations

import ctypes
import ctypes.util
import logging
import platform
import struct
from ctypes import POINTER, Structure, byref, c_char_p, c_long, c_uint32, c_void_p, sizeof
from dataclasses import dataclass

log = logging.getLogger(__name__)

BUNDLES = {"Spotify": "com.spotify.client", "Music": "com.apple.Music"}
REMOTE_AFTER_S = 3.0  # playing with no sound for this long = playing on another device

_KINDS = {
    "blue": "bluetooth", "blea": "bluetooth", "bltn": "builtin", "usb ": "usb", "hdmi": "display",
    "dprt": "display", "thun": "display", "airp": "airplay", "virt": "other", "aggr": "other",
}


@dataclass(frozen=True)
class Output:
    name: str
    kind: str  # bluetooth | builtin | usb | display | airplay | other | remote


def fourcc(s: str) -> int:
    return struct.unpack(">I", s.encode())[0]


def kind_of(transport: int | None) -> str:
    if transport is None:
        return "other"
    try:
        return _KINDS.get(struct.pack(">I", transport).decode("latin-1"), "other")
    except struct.error:
        return "other"


def is_sounding(source: str | None, bundles: set[str]) -> bool:
    """Does this player app (or one of its helper processes) produce sound right now?"""
    b = BUNDLES.get(source or "")
    return bool(b) and any(x == b or x.startswith(b + ".") for x in bundles)


class RemoteTracker:
    """Decides "playing on another device" with a little patience (buffering, track changes)."""

    def __init__(self, after_s: float = REMOTE_AFTER_S) -> None:
        self.after_s = after_s
        self._silent_since: float | None = None
        self._key: tuple | None = None

    def update(self, source: str | None, playing: bool, sounding: bool | None, now: float) -> bool:
        if sounding is None or not playing:  # unknown (older macOS) or paused: keep it simple
            self._silent_since = None
            return False
        if self._key != (source,):
            self._key, self._silent_since = (source,), None
        if sounding:
            self._silent_since = None
            return False
        if self._silent_since is None:
            self._silent_since = now
        return now - self._silent_since >= self.after_s


class _Addr(Structure):
    _fields_ = [("sel", c_uint32), ("scope", c_uint32), ("elem", c_uint32)]


class MacAudio:
    """Thin ctypes wrapper. Every call returns None on failure instead of raising."""

    SYSTEM = 1  # kAudioObjectSystemObject

    def __init__(self) -> None:
        self.ok = platform.system() == "Darwin"
        if not self.ok:
            return
        try:
            self._ca = ctypes.cdll.LoadLibrary(ctypes.util.find_library("CoreAudio"))
            self._cf = ctypes.cdll.LoadLibrary(ctypes.util.find_library("CoreFoundation"))
            self._ca.AudioObjectGetPropertyData.argtypes = [c_uint32, POINTER(_Addr), c_uint32, c_void_p, POINTER(c_uint32), c_void_p]
            self._ca.AudioObjectGetPropertyDataSize.argtypes = [c_uint32, POINTER(_Addr), c_uint32, c_void_p, POINTER(c_uint32)]
            self._cf.CFStringGetCString.argtypes = [c_void_p, c_char_p, c_long, c_uint32]
            self._cf.CFRelease.argtypes = [c_void_p]
        except OSError:
            log.info("CoreAudio not available", exc_info=True)
            self.ok = False

    def _get(self, obj: int, sel: str, ctype):  # noqa: ANN001, ANN202
        a, v = _Addr(fourcc(sel), fourcc("glob"), 0), ctype()
        n = c_uint32(sizeof(v))
        if self._ca.AudioObjectGetPropertyData(obj, byref(a), 0, None, byref(n), byref(v)) != 0:
            return None
        return v.value

    def _string(self, obj: int, sel: str) -> str | None:
        ref = self._get(obj, sel, c_void_p)
        if not ref:
            return None
        buf = ctypes.create_string_buffer(512)
        ok = self._cf.CFStringGetCString(ref, buf, 512, 0x08000100)
        self._cf.CFRelease(ref)
        return buf.value.decode("utf-8", "replace") if ok else None

    def output(self) -> Output | None:
        if not self.ok:
            return None
        try:
            dev = self._get(self.SYSTEM, "dOut", c_uint32)  # default output device
            if not dev:
                return None
            name = self._string(dev, "lnam") or "Mac"
            return Output(name=name, kind=kind_of(self._get(dev, "tran", c_uint32)))
        except Exception:  # noqa: BLE001
            log.debug("audio output read failed", exc_info=True)
            return None

    def sounding_bundles(self) -> set[str] | None:
        """Bundle ids of processes producing sound now; None when macOS can't tell (< 14.2)."""
        if not self.ok:
            return None
        try:
            a, n = _Addr(fourcc("prs#"), fourcc("glob"), 0), c_uint32()
            if self._ca.AudioObjectGetPropertyDataSize(self.SYSTEM, byref(a), 0, None, byref(n)) != 0:
                return None
            arr = (c_uint32 * (n.value // 4))()
            if self._ca.AudioObjectGetPropertyData(self.SYSTEM, byref(a), 0, None, byref(n), arr) != 0:
                return None
            out = set()
            for obj in arr:
                if self._get(obj, "piro", c_uint32):  # kAudioProcessPropertyIsRunningOutput
                    bid = self._string(obj, "pbid")
                    if bid:
                        out.add(bid)
            return out
        except Exception:  # noqa: BLE001
            log.debug("audio process read failed", exc_info=True)
            return None
