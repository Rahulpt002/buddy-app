import asyncio

from deskpanel_agent.collectors.audio_out import Output, RemoteTracker, fourcc, is_sounding, kind_of
from deskpanel_agent.collectors.media import MediaBackend, MediaCollector, Track


def test_kinds_and_bundles():
    assert kind_of(fourcc("blue")) == "bluetooth" and kind_of(fourcc("bltn")) == "builtin"
    assert kind_of(fourcc("airp")) == "airplay" and kind_of(None) == "other" and kind_of(fourcc("zzzz")) == "other"
    assert is_sounding("Spotify", {"com.spotify.client.helper"}) and is_sounding("Music", {"com.apple.Music"})
    assert not is_sounding("Spotify", {"com.apple.Music"}) and not is_sounding("Spotify", {"com.spotify.clientx"})


def test_remote_needs_a_few_silent_seconds_while_playing():
    r = RemoteTracker(after_s=3)
    assert not r.update("Spotify", True, False, 0)
    assert not r.update("Spotify", True, False, 2.9)
    assert r.update("Spotify", True, False, 3.1)          # Spotify Connect on the phone
    assert not r.update("Spotify", True, True, 4)         # sound back on the Mac
    assert not r.update("Spotify", False, False, 10)      # paused is never "remote" by itself
    assert not r.update("Spotify", True, None, 20)        # macOS can't tell: assume the Mac


class FakeAudio:
    ok = True

    def __init__(self):
        self.bundles = {"com.spotify.client"}

    def output(self):
        return Output("WH-1000XM6", "bluetooth")

    def sounding_bundles(self):
        return self.bundles


async def test_media_reports_headphones_then_another_device(monkeypatch):
    audio = FakeAudio()
    c = MediaCollector(MediaBackend(), audio=audio)
    c.remote.after_s = 0
    sent = []
    c.publish = lambda topic, data: sent.append((topic, data))
    t = Track(app="Spotify", playing=True, title="S", artist="A", album="L", duration_ms=1000,
              position_ms=0, art_url=None, track_id="Spotify:1")
    await c._update(t)
    media = [d for tp, d in sent if tp == "media"]
    assert media[-1].output.name == "WH-1000XM6" and media[-1].output.kind == "bluetooth"
    audio.bundles = {"com.apple.Music"}  # Spotify silent here: playing through Spotify Connect
    await c._update(t)
    media = [d for tp, d in sent if tp == "media"]
    assert media[-1].output.kind == "remote" and media[-1].output.name == "Another device"
    paused = Track(**{**t.__dict__, "playing": False})
    await c._update(paused)
    assert c.output.kind == "remote"  # still over there while paused
