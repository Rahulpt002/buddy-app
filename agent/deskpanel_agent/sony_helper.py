"""Bluetooth helper for the headphones collector (macOS): `python -m deskpanel_agent.sony_helper ADDR`.

`python -m deskpanel_agent.sony_helper --find` only prints the connected Sony headset as JSON
(`["WH-1000XM6", "58-18-…"]` or `null`) and exits: a fresh process's view of Bluetooth, for an
agent that has been running long enough to lose track of it.

IOBluetooth delivers channel events on the process's main run loop, which in the agent is busy
with asyncio, so the RFCOMM channel lives here instead: this process's main thread only runs
the run loop. It's started by the agent (so macOS's Bluetooth permission of the app that runs
the agent applies) and talks JSON lines:

  stdin  {"id": 1, "payload": [0x66, 0x19], "expect": 0x67, "timeout": 2.5}
  stdout {"t": "open"} | {"t": "res", "id": 1, "payload": [...]} | {"t": "res", "id": 1, "error": "..."}
         {"t": "notify", "payload": [...]} | {"t": "error", "message": "..."} | {"t": "closed"}

Every payload is checked against the same allow-list as the collector before it's sent.
"""
from __future__ import annotations

import json
import queue
import sys
import threading
import time

from .collectors.headphones import ACK, CMD, SONY_UUID, decode, encode, permits


def out(msg: dict) -> None:
    sys.stdout.write(json.dumps(msg) + "\n")
    sys.stdout.flush()


def main(address: str) -> int:  # noqa: C901
    import IOBluetooth
    from Foundation import NSDate, NSObject, NSRunLoop

    jobs: queue.Queue = queue.Queue()
    state = {"open": None, "closed": False}
    rx = bytearray()
    frames: list = []

    class Delegate(NSObject):
        def rfcommChannelOpenComplete_status_(self, ch, status):  # noqa: N802, ANN001
            state["open"] = status

        def rfcommChannelData_data_length_(self, ch, data, length):  # noqa: N802, ANN001
            chunk = data if isinstance(data, (bytes, bytearray)) else bytes(data[:length])
            rx.extend(bytes(chunk[:length]))
            frames.extend(decode(rx))

        def rfcommChannelClosed_(self, ch):  # noqa: N802, ANN001
            state["closed"] = True

    def read_stdin() -> None:
        for line in sys.stdin:
            try:
                jobs.put(json.loads(line))
            except ValueError:
                continue
        jobs.put(None)  # agent went away

    threading.Thread(target=read_stdin, daemon=True).start()

    dev = next((d for d in IOBluetooth.IOBluetoothDevice.pairedDevices() or []
                if (d.addressString() or "").lower() == address.lower()), None)
    if dev is None or not dev.isConnected():
        out({"t": "error", "message": "headphones not connected"})
        return 1
    channel_id = 9
    for r in dev.services() or []:
        rc, cid = r.getRFCOMMChannelID_(None)
        a = (r.attributes() or {}).get(1)
        if rc == 0 and a is not None and SONY_UUID.replace("-", "") in str(a).replace(" ", "").lower():
            channel_id = cid
            break

    loop = NSRunLoop.currentRunLoop()

    def spin(seconds: float) -> None:
        loop.runUntilDate_(NSDate.dateWithTimeIntervalSinceNow_(seconds))

    delegate = Delegate.alloc().init()
    rc, ch = dev.openRFCOMMChannelAsync_withChannelID_delegate_(None, channel_id, delegate)
    if rc != 0 or ch is None:
        out({"t": "error", "message": f"open failed ({rc & 0xFFFFFFFF:#x})"})
        return 1
    deadline = time.monotonic() + 10
    while state["open"] is None and time.monotonic() < deadline:
        spin(0.05)
    if state["open"] != 0:
        st = state["open"]
        out({"t": "error", "message": "open timed out" if st is None else f"open failed ({st & 0xFFFFFFFF:#x})"})
        ch.closeChannel()
        return 1
    out({"t": "open"})

    seq, job = 0, None  # job: (id, expect, deadline)

    def write(b: bytes) -> None:
        ch.writeSync_length_(b, len(b))

    try:
        while not state["closed"]:
            if job is None:
                try:
                    j = jobs.get_nowait()
                except queue.Empty:
                    j = False
                if j is None:
                    break  # stdin closed
                if j:
                    p = list(j.get("payload") or [])
                    if not permits(p):
                        out({"t": "res", "id": j.get("id"), "error": "refused"})
                    else:
                        job = (j.get("id"), int(j.get("expect", -1)), time.monotonic() + float(j.get("timeout", 2.5)))
                        write(encode(CMD, seq, p))
            spin(0.03)
            while frames:
                fr = frames.pop(0)
                if fr.data_type == ACK:
                    seq = fr.seq  # our next request rides the flipped sequence number
                    continue
                write(encode(ACK, (1 - fr.seq) & 255, b""))  # unacked frames get resent
                if job and fr.opcode == job[1]:
                    out({"t": "res", "id": job[0], "payload": list(fr.payload)})
                    job = None
                else:
                    out({"t": "notify", "payload": list(fr.payload)})
            if job and time.monotonic() > job[2]:
                out({"t": "res", "id": job[0], "error": "no answer"})
                job = None
    finally:
        try:
            ch.closeChannel()
        except Exception:  # noqa: BLE001
            pass
        out({"t": "closed"})
    return 0


if __name__ == "__main__":
    if sys.argv[1:] == ["--find"]:
        from .collectors.headphones import find_headset

        print(json.dumps(find_headset()))
        raise SystemExit(0)
    raise SystemExit(main(sys.argv[1]) if len(sys.argv) > 1 else 2)
