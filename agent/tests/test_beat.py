"""media.beat: the Swift beat helper's output parsing, the macOS version gate, and (on a Mac with
swiftc) the helper itself finding the tempo and beats of generated drum loops."""
import asyncio
import json
import math
import random
import shutil
import struct
import subprocess
import wave

import pytest

from deskpanel_agent.collectors.beat import BeatCollector, mac_supported, parse_line


def test_parse_lines():
    assert parse_line('{"t":"beat","bpm":123.44,"anchor_ms":1764580000123.4,"conf":1.7,"level":0.41}') == {
        "status": "ok", "live": True, "bpm": 123.4, "anchor_ms": 1764580000123, "conf": 1.0, "level": 0.41}
    assert parse_line('{"t":"silent","why":"no player"}') == {"status": "ok", "live": False, "why": "no player"}
    assert parse_line('{"t":"error","message":"tap failed (-1)"}')["status"] == "error"
    assert parse_line('{"t":"beat","bpm":999,"anchor_ms":1}') is None  # nonsense tempo
    assert parse_line("not json") is None and parse_line("[1]") is None


def test_macos_gate():
    assert mac_supported("14.2") and mac_supported("15.0") and mac_supported("27.2.1")
    assert not mac_supported("14.1") and not mac_supported("13.6") and not mac_supported("")


def _loop(path, bpm, secs=12, sr=44100, start=0.137):
    n, beat = int(secs * sr), 60 / bpm
    x = [0.0] * n
    rnd = random.Random(1)

    def add(t, f, dur, amp, noise=False):
        i0 = int(t * sr)
        for i in range(int(dur * sr)):
            if i0 + i >= n:
                break
            env = math.exp(-i / (sr * dur / 5))
            v = rnd.uniform(-1, 1) if noise else math.sin(2 * math.pi * f * i / sr * (1 - 0.5 * i / (sr * dur)))
            x[i0 + i] += amp * env * v

    k, t = 0, start
    while t < secs:
        add(t, 60, .25, .8)
        add(t, 0, .008, .5, True)  # kick with a click
        if k % 2:
            add(t, 0, .12, .35, True)  # snare on 2 and 4
        add(t + beat / 2, 0, .04, .15, True)  # off-beat hats
        k, t = k + 1, t + beat
    m = max(abs(v) for v in x)
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes(b"".join(struct.pack("<h", int(v / m * 30000)) for v in x))


@pytest.mark.skipif(not shutil.which("swiftc"), reason="needs the Swift compiler (macOS)")
def test_helper_finds_tempo_and_beats(tmp_path):
    exe = asyncio.run(BeatCollector(bin_dir=tmp_path / "bin").build())
    assert exe and exe.exists()
    for bpm in (95, 128):
        wav = tmp_path / f"{bpm}.wav"
        _loop(wav, bpm)
        out = json.loads(subprocess.run([str(exe), "--wav", str(wav)], capture_output=True, text=True, timeout=60).stdout)
        assert abs(out["bpm"] - bpm) < 2, out
        beat = 60 / bpm
        phase = ((out["anchor_ms"] / 1000 - 0.137) / beat) % 1
        assert min(phase, 1 - phase) * beat < 0.04, f"beat off by {min(phase, 1 - phase) * beat * 1000:.0f} ms"
    # a second build with the same source reuses the binary
    assert asyncio.run(BeatCollector(bin_dir=tmp_path / "bin").build()) == exe
