"""IR encoding, Flipper .ir parsing and LIRC sending for aston-ir.

Everything here is plain Python (no Qt), so it can be tested on its own:
    python3 irproto.py --selftest
"""
import array
import errno
import fcntl
import hashlib
import os
import re
import struct
import threading
import time

# ---------------------------------------------------------------- LIRC
LIRC_SET_SEND_MODE = 0x40046911        # _IOW('i', 0x11, __u32)
LIRC_SET_SEND_CARRIER = 0x40046913     # _IOW('i', 0x13, __u32)
LIRC_SET_SEND_DUTY_CYCLE = 0x40046915  # _IOW('i', 0x15, __u32)
LIRC_MODE_PULSE = 0x2
MAX_DURATION = 500000                  # kernel limit per element (us)
CHUNK_GAP = 5000                       # split long signals at spaces >= this (us); headers are <= 4.7 ms


class Signal:
    """A ready-to-send IR signal: carrier (Hz), duty (%), pulse/space list (us)."""

    def __init__(self, carrier, duty, durations):
        self.carrier = int(carrier) if carrier else 38000
        self.duty = int(duty) if duty else 33
        d = [max(1, min(MAX_DURATION, int(round(x)))) for x in durations]
        if len(d) % 2 == 0:          # must start and end with a pulse
            d = d[:-1]
        self.durations = d

    def chunks(self):
        """Split at long spaces: [(pulses_and_spaces, gap_after_us), ...]."""
        out, cur = [], []
        d = self.durations
        for i, v in enumerate(d):
            if i % 2 == 1 and v >= CHUNK_GAP:
                out.append((cur, v))
                cur = []
            else:
                cur.append(v)
        out.append((cur, 0))
        return out


class UnsupportedProtocol(Exception):
    pass


class LircSender:
    def __init__(self, device="/dev/lirc0"):
        self.device = device
        self.lock = threading.Lock()

    def available(self):
        return os.path.exists(self.device)

    def writable(self):
        return os.access(self.device, os.W_OK)

    def _write(self, fd, durations):
        data = array.array("I", durations)
        os.write(fd, data.tobytes())

    def send(self, sig):
        with self.lock:
            fd = os.open(self.device, os.O_RDWR)
            try:
                for req, val in ((LIRC_SET_SEND_MODE, LIRC_MODE_PULSE),
                                 (LIRC_SET_SEND_CARRIER, sig.carrier),
                                 (LIRC_SET_SEND_DUTY_CYCLE, sig.duty)):
                    try:
                        fcntl.ioctl(fd, req, struct.pack("I", val))
                    except OSError:
                        pass
                try:
                    self._write(fd, sig.durations)
                except OSError as e:
                    # some drivers (ir-spi) have a per-write buffer limit:
                    # send frame by frame, sleeping through the long gaps
                    if e.errno not in (errno.EINVAL, errno.EMSGSIZE, errno.ENOMEM):
                        raise
                    for part, gap in sig.chunks():
                        if part:
                            self._write(fd, part)
                        if gap:
                            time.sleep(gap / 1e6)
            finally:
                os.close(fd)


# ---------------------------------------------------------------- helpers
def lsb(value, n):
    return [(value >> i) & 1 for i in range(n)]


def msb(value, n):
    return [(value >> (n - 1 - i)) & 1 for i in range(n)]


def pulse_distance(bits, mark, one, zero):
    out = []
    for b in bits:
        out += [mark, one if b else zero]
    return out


def levels_to_durations(levels):
    """[(level, us), ...] -> pulse/space list starting and ending with a pulse."""
    merged = []
    for lvl, us in levels:
        if merged and merged[-1][0] == lvl:
            merged[-1][1] += us
        else:
            merged.append([lvl, us])
    while merged and merged[0][0] == 0:
        merged.pop(0)
    while merged and merged[-1][0] == 0:
        merged.pop()
    return [us for _, us in merged]


# ---------------------------------------------------------------- consumer protocols
_toggle = {}


def _next_toggle(key):
    _toggle[key] = _toggle.get(key, 0) ^ 1
    return _toggle[key]


def enc_nec(addr, cmd, kind="NEC"):
    if kind == "NEC":
        a, c = addr & 0xFF, cmd & 0xFF
        bits = lsb(a, 8) + lsb(a ^ 0xFF, 8) + lsb(c, 8) + lsb(c ^ 0xFF, 8)
    elif kind == "NECext":
        a = addr & 0xFFFF
        c = cmd & 0xFFFF
        if c >> 8 == 0 and c != 0xFF:      # old files store only the 8-bit command
            c |= (c ^ 0xFF) << 8
        bits = lsb(a, 16) + lsb(c, 16)
    elif kind == "NEC42":
        a, c = addr & 0x1FFF, cmd & 0xFF
        bits = lsb(a, 13) + lsb(a ^ 0x1FFF, 13) + lsb(c, 8) + lsb(c ^ 0xFF, 8)
    elif kind == "NEC42ext":
        a, c = addr & 0x3FFFFFF, cmd & 0xFFFF
        bits = lsb(a, 26) + lsb(c, 16)
    else:
        raise UnsupportedProtocol(kind)
    d = [9000, 4500] + pulse_distance(bits, 560, 1690, 560) + [560]
    gap = max(108000 - sum(d), 20000)
    d += [gap, 9000, 2250, 560]           # one NEC repeat code
    return Signal(38000, 33, d)


def enc_samsung32(addr, cmd):
    a, c = addr & 0xFF, cmd & 0xFF
    bits = lsb(a, 8) + lsb(a, 8) + lsb(c, 8) + lsb(c ^ 0xFF, 8)
    d = [4500, 4500] + pulse_distance(bits, 560, 1690, 560) + [560]
    return Signal(38000, 33, d)


def enc_rc5(addr, cmd):
    t = _next_toggle(("rc5", addr))
    second = 0 if cmd & 0x40 else 1         # RC5X: inverted command bit 6
    bits = [1, second, t] + msb(addr & 0x1F, 5) + msb(cmd & 0x3F, 6)
    levels = []
    for b in bits:
        levels += [(0, 889), (1, 889)] if b else [(1, 889), (0, 889)]
    return Signal(36000, 33, levels_to_durations(levels))


def enc_rc6(addr, cmd):
    t = _next_toggle(("rc6", addr))

    def bit(b, us=444):
        return [(1, us), (0, us)] if b else [(0, us), (1, us)]

    levels = [(1, 2666), (0, 889)] + bit(1)
    for b in (0, 0, 0):
        levels += bit(b)
    levels += bit(t, 889)
    for b in msb(addr & 0xFF, 8) + msb(cmd & 0xFF, 8):
        levels += bit(b)
    return Signal(36000, 33, levels_to_durations(levels))


def enc_sirc(addr, cmd, addr_bits):
    bits = lsb(cmd & 0x7F, 7) + lsb(addr & ((1 << addr_bits) - 1), addr_bits)
    frame = [2400, 600]
    for b in bits:
        frame += [1200 if b else 600, 600]
    frame = frame[:-1]
    gap = max(45000 - sum(frame), 10000)
    d = frame + [gap] + frame + [gap] + frame
    return Signal(40000, 33, d)


def enc_rca(addr, cmd):
    a, c = addr & 0xF, cmd & 0xFF
    bits = msb(a, 4) + msb(c, 8) + msb(a ^ 0xF, 4) + msb(c ^ 0xFF, 8)
    d = [4000, 4000] + pulse_distance(bits, 500, 2000, 1000) + [500]
    return Signal(56000, 33, d)


def enc_pioneer(addr, cmd):
    a, c = addr & 0xFF, cmd & 0xFF
    bits = lsb(a, 8) + lsb(a ^ 0xFF, 8) + lsb(c, 8) + lsb(c ^ 0xFF, 8)
    frame = [8500, 4250] + pulse_distance(bits, 500, 1500, 500) + [500]
    gap = max(26000, 50000 - sum(frame))
    return Signal(40000, 33, frame + [gap] + frame)


PARSED = {
    "NEC": lambda a, c: enc_nec(a, c, "NEC"),
    "NECext": lambda a, c: enc_nec(a, c, "NECext"),
    "NEC42": lambda a, c: enc_nec(a, c, "NEC42"),
    "NEC42ext": lambda a, c: enc_nec(a, c, "NEC42ext"),
    "Samsung32": enc_samsung32,
    "RC5": enc_rc5,
    "RC5X": enc_rc5,
    "RC6": enc_rc6,
    "SIRC": lambda a, c: enc_sirc(a, c, 5),
    "SIRC15": lambda a, c: enc_sirc(a, c, 8),
    "SIRC20": lambda a, c: enc_sirc(a, c, 13),
    "RCA": enc_rca,
    "Pioneer": enc_pioneer,
}


# ---------------------------------------------------------------- AC protocols
AC_MODES = ["cool", "heat", "dry", "fan", "auto"]
AC_FANS = ["auto", "low", "med", "high"]
AC_TEMP_MIN, AC_TEMP_MAX = 17, 30


def _rev8(b):
    return int("{:08b}".format(b & 0xFF)[::-1], 2)


def midea_checksum(state48):
    s = 0
    t = state48
    for _ in range(5):
        t >>= 8
        s += _rev8(t & 0xFF)
    return _rev8((256 - (s & 0xFF)) & 0xFF)


def midea_state(power, mode, temp, fan):
    """48-bit Midea AC state (IRremoteESP8266 layout, Celsius)."""
    modes = {"cool": 0, "dry": 1, "auto": 2, "heat": 3, "fan": 4}
    fans = {"auto": 0, "low": 1, "med": 2, "high": 3}
    temp = max(AC_TEMP_MIN, min(AC_TEMP_MAX, int(temp)))
    b5 = 0xA1
    b4 = (0x80 if power else 0) | (fans[fan] << 3) | modes[mode]
    b3 = 0x40 | (temp - AC_TEMP_MIN)
    b2 = 0xFF   # off-timer off, beep bit as the stock remote
    b1 = 0xFF   # room sensor temperature not sent
    st = (b5 << 40) | (b4 << 32) | (b3 << 24) | (b2 << 16) | (b1 << 8)
    return st | midea_checksum(st)


def enc_midea(power, mode, temp, fan):
    st = midea_state(power, mode, temp, fan)
    d = []
    for word in (st, st ^ 0xFFFFFFFFFFFF):          # normal + inverted copy
        d += [4480, 4480] + pulse_distance(msb(word, 48), 560, 1680, 560) + [560, 5600]
    return Signal(38000, 33, d)


COOLIX_TEMPS = [0b0000, 0b0001, 0b0011, 0b0010, 0b0110, 0b0111, 0b0101,
                0b0100, 0b1100, 0b1101, 0b1001, 0b1000, 0b1010, 0b1011]   # 17..30 C
COOLIX_OFF = 0xB27BE0


def coolix_state(power, mode, temp, fan):
    """24-bit Coolix state (Midea-made units sold under many brands)."""
    if not power:
        return COOLIX_OFF
    temp = max(AC_TEMP_MIN, min(AC_TEMP_MAX, int(temp)))
    modes = {"cool": 0b00, "dry": 0b01, "auto": 0b10, "heat": 0b11, "fan": 0b01}
    fans = {"auto": 0b101, "low": 0b100, "med": 0b010, "high": 0b001}
    t = COOLIX_TEMPS[temp - AC_TEMP_MIN]
    m = modes[mode]
    f = fans[fan]
    if mode == "fan":
        t = 0b1110
    if mode in ("auto", "dry"):
        f = 0b000
    b0 = (t << 4) | (m << 2)
    b1 = 0b11111 | (f << 5)        # room sensor temperature not sent
    return (0xB2 << 16) | (b1 << 8) | b0


def enc_coolix(power, mode, temp, fan):
    st = coolix_state(power, mode, temp, fan)
    d = []
    for _ in range(2):
        d += [4692, 4416]
        for i in (2, 1, 0):
            byte = (st >> (8 * i)) & 0xFF
            d += pulse_distance(msb(byte, 8) + msb(byte ^ 0xFF, 8), 552, 1656, 552)
        d += [552, 5244]
    return Signal(38000, 33, d)


AC_PROTOCOLS = {
    "midea": ("Midea", enc_midea),
    "coolix": ("Coolix (Midea-made, many brands)", enc_coolix),
}


# ---------------------------------------------------------------- encode any spec
def encode(spec):
    t = spec.get("type")
    if t == "raw":
        duty = spec.get("duty", 0.33)
        duty = duty * 100 if duty <= 1 else duty
        return Signal(spec.get("frequency", 38000), duty, spec["data"])
    if t == "parsed":
        fn = PARSED.get(spec["protocol"])
        if not fn:
            raise UnsupportedProtocol(spec["protocol"])
        return fn(spec["address"], spec["command"])
    if t == "acproto":
        s = spec["state"]
        return AC_PROTOCOLS[spec["protocol"]][1](s["power"], s["mode"], s["temp"], s["fan"])
    raise UnsupportedProtocol(str(t))


def signature(spec):
    if spec.get("type") == "parsed":
        return "p:%s:%x:%x" % (spec["protocol"], spec["address"], spec["command"])
    if spec.get("type") == "raw":
        q = ",".join(str(int(x) // 100) for x in spec["data"])
        return "r:" + hashlib.sha1(q.encode()).hexdigest()
    return repr(spec)


# ---------------------------------------------------------------- Flipper .ir files
def _hex_le(s):
    b = bytes.fromhex(re.sub(r"\s+", "", s))
    return int.from_bytes(b, "little")


def parse_ir_file(path):
    """Return [(button_name, spec), ...] for a Flipper Zero .ir file."""
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            text = f.read()
    except OSError:
        return []
    buttons = []
    cur = {}

    def flush():
        if "name" not in cur:
            return
        try:
            if cur.get("type") == "parsed" and cur.get("protocol") in PARSED:
                spec = {"type": "parsed", "protocol": cur["protocol"],
                        "address": _hex_le(cur.get("address", "00")),
                        "command": _hex_le(cur.get("command", "00"))}
            elif cur.get("type") == "raw" and cur.get("data"):
                data = [int(x) for x in cur["data"].split()]
                if len(data) < 3:
                    return
                spec = {"type": "raw", "frequency": int(cur.get("frequency", 38000)),
                        "duty": float(cur.get("duty_cycle", 0.33)), "data": data}
            else:
                return
        except ValueError:
            return
        buttons.append((cur["name"], spec))

    for line in text.splitlines():
        line = line.strip()
        if line.startswith("#"):
            flush()
            cur = {}
            continue
        if ":" in line:
            k, v = line.split(":", 1)
            k, v = k.strip().lower(), v.strip()
            if k == "name" and "name" in cur:
                flush()
                cur = {}
            if k == "data" and "data" in cur:   # some files wrap data lines
                cur["data"] += " " + v
            else:
                cur[k] = v
    flush()
    return buttons


# ---------------------------------------------------------------- button names
ALIASES = {
    "pwr": "power", "powr": "power", "onoff": "power", "standby": "power",
    "powertoggle": "power", "poweronoff": "power",
    "volumeup": "volup", "volplus": "volup", "vup": "volup", "volumeupup": "volup",
    "volumedown": "voldn", "voldown": "voldn", "volminus": "voldn", "vdn": "voldn",
    "volumedn": "voldn",
    "channelup": "chup", "chnext": "chup", "chplus": "chup", "pup": "chup",
    "progup": "chup", "prup": "chup", "chanup": "chup", "channelnext": "chup",
    "chdown": "chdn", "channeldown": "chdn", "chprev": "chdn", "chminus": "chdn",
    "pdn": "chdn", "progdn": "chdn", "prdn": "chdn", "chandn": "chdn",
    "chandown": "chdn", "channeldn": "chdn", "channelprev": "chdn",
    "muting": "mute", "dn": "down", "enter": "ok", "select": "ok", "okay": "ok",
    "return": "back", "source": "input", "inputsource": "input", "av": "input",
    "tvav": "input", "src": "input", "display": "info", "setup": "settings",
    "epg": "guide", "rewind": "rew", "fastforward": "ff", "previous": "prev",
}


def canon(name):
    s = name.lower().replace("+", "up").replace("-", "dn")
    s = re.sub(r"[^a-z0-9]", "", s)
    m = re.fullmatch(r"(?:num|key|digit|btn|number|n)?([0-9])", s)
    if m:
        return "d" + m.group(1)
    return ALIASES.get(s, s)


POWER_KEYS = ["power", "poweron", "on", "off", "poweroff"]
CONFIRM_KEYS = ["volup", "mute", "chup", "voldn", "chdn", "input", "menu"]
AC_TEST_KEYS = ["power", "on", "poweron", "off", "poweroff"]
AC_CONFIRM_KEYS = ["off", "poweroff", "power", "on"]


def find_key(buttons, keys, prefix_ok=(), exclude=None):
    names = {}
    for name, spec in buttons:
        names.setdefault(canon(name), (name, spec))
    for k in keys:
        if k in names and names[k][0] != exclude:
            return names[k]
    for p in prefix_ok:
        for c, v in names.items():
            if c.startswith(p) and v[0] != exclude:
                return v
    return None


# ---------------------------------------------------------------- self test
def _selftest():
    # Midea default state from IRremoteESP8266 (kMideaACDefaultState)
    assert midea_checksum(0xA1826FFFFF00) == 0x62, hex(midea_checksum(0xA1826FFFFF00))
    st = midea_state(True, "cool", 24, "auto")
    assert st >> 40 == 0xA1 and (st >> 32) & 0xFF == 0x80 and (st >> 24) & 0xFF == 0x47, hex(st)
    assert midea_checksum(st & ~0xFF) == st & 0xFF
    s = enc_midea(True, "cool", 24, "auto")
    assert len(s.durations) == 2 * (2 + 96 + 2) - 1, len(s.durations)
    assert coolix_state(False, "cool", 24, "auto") == 0xB27BE0
    assert coolix_state(True, "auto", 25, "auto") == 0xB21FC8, hex(coolix_state(True, "auto", 25, "auto"))
    assert len(enc_coolix(True, "cool", 24, "auto").durations) == 2 * (2 + 96 + 2) - 1
    n = enc_nec(0x04, 0x08)
    assert n.durations[:2] == [9000, 4500] and len(n.durations) == 2 + 64 + 1 + 1 + 3
    # NEC bits: addr 0x04 LSB first -> 0,0,1,0,0,0,0,0
    assert [1 if n.durations[3 + 2 * i] > 1000 else 0 for i in range(8)] == lsb(4, 8)
    assert enc_nec(0x04, 0x0B, "NECext").durations[2 + 33] == 1690   # cmd bit after addr16
    r5 = enc_rc5(0x00, 0x0C)
    assert r5.durations[0] == 889 and len(r5.durations) % 2 == 1
    assert sum(r5.durations) <= 14 * 1778
    r6 = enc_rc6(0x00, 0x0C)
    assert r6.durations[0] == 2666 and len(r6.durations) % 2 == 1
    sc = enc_sirc(0x01, 0x15, 5)
    assert sc.carrier == 40000 and sc.durations[0] == 2400
    assert canon("Vol+") == "volup" and canon("CH-") == "chdn" and canon("Num_5") == "d5"
    assert canon("POWER") == "power" and canon("Ok") == "ok"
    sample = """Filetype: IR signals file
Version: 1
#
name: Power
type: parsed
protocol: NECext
address: 04 E7 00 00
command: 08 F7 00 00
#
name: Vol_up
type: raw
frequency: 38000
duty_cycle: 0.330000
data: 9000 4500 560 560 560 1690 560
"""
    import tempfile
    with tempfile.NamedTemporaryFile("w", suffix=".ir", delete=False) as f:
        f.write(sample)
    b = parse_ir_file(f.name)
    os.unlink(f.name)
    assert [x[0] for x in b] == ["Power", "Vol_up"], b
    assert b[0][1]["address"] == 0xE704 and b[0][1]["command"] == 0xF708
    assert encode(b[1][1]).durations == [9000, 4500, 560, 560, 560, 1690, 560]
    long = Signal(38000, 33, [9000, 4500, 560, 40000, 9000, 2250, 560])
    assert long.chunks() == [([9000, 4500, 560], 40000), ([9000, 2250, 560], 0)]
    print("selftest OK")


if __name__ == "__main__":
    import sys
    if "--selftest" in sys.argv:
        _selftest()
