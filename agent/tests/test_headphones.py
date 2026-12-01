from deskpanel_agent.collectors.headphones import (
    ALLOWED, FORBIDDEN, SonyLink, ambient_set, decode, encode, parse_ambient, parse_battery, permits,
)


def test_frame_round_trip_with_escaping():
    payload = bytes([0x68, 0x19, 0x01, 0x3E, 0x3C, 0x3D, 0x05])  # bytes that must be escaped
    f = encode(0x0C, 1, payload)
    assert f[0] == 0x3E and f[-1] == 0x3C and 0x3E not in f[1:-1] and 0x3C not in f[1:-1]
    buf = bytearray(b"\x00junk" + f + f[:5])  # leading noise and a partial second frame
    (fr,) = decode(buf)
    assert (fr.data_type, fr.seq, fr.payload) == (0x0C, 1, payload)
    assert bytes(buf) == f[:5]  # the partial tail is kept for the next read


def test_bad_checksum_is_dropped():
    f = bytearray(encode(0x0C, 0, [0x66, 0x19]))
    f[-2] ^= 0xFF
    assert decode(f) == []


def test_known_frame_bytes():
    # battery request: type 0x0C, seq 0, len 2, [0x22, 0x00], checksum 0x30
    assert encode(0x0C, 0, [0x22, 0x00]).hex() == "3e0c0000000002220030" + "3c"


def test_parse_modes_and_battery():
    assert parse_ambient(bytes([0x67, 0x19, 1, 1, 0, 0, 20, 0, 0])).mode == "nc"
    a = parse_ambient(bytes([0x69, 0x19, 1, 1, 1, 1, 12]))
    assert (a.mode, a.voice, a.level) == ("ambient", True, 12)
    assert parse_ambient(bytes([0x67, 0x19, 1, 0, 0, 0, 0])).mode == "off"
    assert parse_ambient(b"\x67\x19") is None and parse_ambient(bytes([0x57, 0, 0, 0, 0, 0, 0])) is None
    assert parse_battery(bytes([0x23, 0, 85, 1])) == (85, True)
    assert ambient_set(0x19, "ambient", True, 12) == [0x68, 0x19, 1, 1, 1, 1, 12]
    assert ambient_set(0x19, "off", False, 99) == [0x68, 0x19, 1, 0, 0, 0, 20]


def test_only_safe_commands_can_be_sent():
    assert ALLOWED == {0x04, 0x22, 0x66, 0x68} and not ALLOWED & FORBIDDEN
    for op in (0x98, 0x24, 0x2D, 0xF8, 0xFC, 0xC4, 0x00, 0x58):  # reboot, power off, firmware, reset...
        assert not permits([op, 0x09])
    link = SonyLink("00-00-00-00-00-00", lambda p: None)  # never started: no Bluetooth needed
    f = link.request([0x98, 0x00], 0x99)
    assert f.done() and "refused" in str(f.exception())
    assert link._waiting == {}  # nothing sent to the headphones
