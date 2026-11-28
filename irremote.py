#!/usr/bin/env python3
"""aston-ir: a Kirigami IR remote for Linux phones (/dev/lirc0 + Flipper-IRDB)."""
__version__ = "0.7.0"

import json
import re
import os
import sys
import threading
import uuid

from PySide6.QtCore import QObject, QUrl, Signal as QtSignal, Slot
from PySide6.QtQml import QQmlApplicationEngine

import irproto as ir

APP_DIR = os.path.dirname(os.path.abspath(__file__))
DATA_DIR = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"),
                        "aston-ir")
SYSTEM_DB = "/usr/share/flipper-irdb"


def find_db():
    """$IRDB_PATH, else a user clone in the data dir (newer codes), else the packaged database."""
    env = os.environ.get("IRDB_PATH")
    if env:
        return env
    user = os.path.join(DATA_DIR, "Flipper-IRDB")
    return user if os.path.isdir(user) else SYSTEM_DB


DB_DIR = find_db()
REMOTES_FILE = os.path.join(DATA_DIR, "remotes.json")

OTHER_AC = "Other / not listed (try AC protocols)"
SHOWN_KEYS = {"power", "mute", "input", "volup", "voldn", "chup", "chdn", "up", "down",
              "left", "right", "ok", "back", "home", "menu", "exit", "info", "settings",
              "guide", "play", "pause", "playpause", "stop", "rew", "ff", "next", "prev",
              "d0", "d1", "d2", "d3", "d4", "d5", "d6", "d7", "d8", "d9"}


# (match on lowercase folder name, title, icon, fallback icon, noun, rank); first match wins
CATEGORY_META = [
    (lambda c: c in ("acs", "ac") or "air_cond" in c, "Air conditioner", "ac", "", "air conditioner", 1),
    (lambda c: c in ("tvs", "tv", "televisions"), "TV", "tv", "", "TV", 0),
    (lambda c: "cable" in c or "set_top" in c or "settop" in c or "satellite" in c, "Set-top box", "settop", "", "box", 2),
    (lambda c: "projector" in c, "Projector", "projector", "", "projector", 3),
    (lambda c: "fan" in c, "Fan", "fan", "", "fan", 4),
    (lambda c: "soundbar" in c or "speaker" in c, "Soundbar & speakers", "speaker", "", "speaker", 5),
    (lambda c: "receiver" in c or "amplifier" in c, "AV receiver", "receiver", "", "receiver", 6),
    (lambda c: "streaming" in c or "media_player" in c, "Streaming device", "streaming", "", "player", 7),
    (lambda c: "dvd" in c or "blu" in c or "laserdisc" in c, "DVD / Blu-ray", "disc", "", "player", 8),
    (lambda c: "light" in c or "led" in c, "Lights", "light", "", "light", 9),
    (lambda c: "purifier" in c or "humidifier" in c, "Air purifier", "purifier", "", "purifier", 10),
    (lambda c: "heater" in c or "fireplace" in c, "Heater", "heater", "", "heater", 11),
    (lambda c: "camera" in c, "Camera", "camera", "", "camera", 50),
    (lambda c: "monitor" in c, "Monitor", "monitor", "", "monitor", 50),
    (lambda c: "console" in c, "Game console", "console", "", "console", 50),
]


# most popular brands per device type, 2026 (shown first, only if the database has them).
# TVs: global shipment leaders (Samsung, TCL, Hisense, LG, Xiaomi ...).
# ACs: what is actually sold for homes in Saudi Arabia / the Gulf.
POPULAR = {
    "TV": ["Samsung", "TCL", "Hisense", "LG", "Xiaomi", "Sony", "Skyworth", "Philips",
           "Haier", "Panasonic", "Sharp"],
    "Air conditioner": ["Gree", "LG", "Samsung", "Midea", "Daikin", "Carrier", "Mitsubishi",
                        "Panasonic", "Haier", "TCL", "Hisense", "General", "Zamil", "Classpro"],
    "Projector": ["Epson", "BenQ", "Optoma", "ViewSonic", "XGIMI", "Sony", "LG", "Acer"],
    "Fan": ["Xiaomi", "Dyson", "Midea", "Honeywell", "Panasonic"],
    "Soundbar & speakers": ["Samsung", "LG", "Sony", "Bose", "JBL", "Sonos", "Yamaha", "TCL", "Hisense", "Xiaomi"],
    "AV receiver": ["Denon", "Yamaha", "Marantz", "Onkyo", "Sony", "Pioneer"],
    "Set-top box": ["Humax", "Huawei", "ZTE", "Samsung", "Arris", "Technicolor"],
    "Streaming device": ["Apple", "Amazon", "Google", "Roku", "Xiaomi", "Nvidia"],
    "DVD / Blu-ray": ["Samsung", "LG", "Sony", "Panasonic"],
}


def _norm(name):
    return re.sub(r"[^a-z0-9]", "", name.lower())


def cat_meta(cat):
    c = cat.lower()
    for match, title, icon, fb, noun, rank in CATEGORY_META:
        if match(c):
            return {"title": title, "icon": icon, "fallback": fb, "noun": noun, "rank": rank}
    return {"title": cat.replace("_", " "), "icon": "remote",
            "fallback": "", "noun": "device", "rank": 99}


def is_ac_category(cat):
    c = cat.lower()
    return c in ("acs", "ac", "air_conditioners", "airconditioners") or "air_cond" in c


def has_ir_files(path):
    for _root, _dirs, files in os.walk(path):
        if any(f.lower().endswith(".ir") for f in files):
            return True
    return False


class Candidate:
    def __init__(self, label, test, confirm, buttons=None, protocol=None):
        self.label = label            # shown to the user
        self.test = test              # (button name, spec)
        self.confirm = confirm        # (button name, spec) or None
        self.buttons = buttons        # [(name, spec)] for file remotes
        self.protocol = protocol      # AC protocol id for encoder remotes


class Backend(QObject):
    message = QtSignal(str)
    remotesChanged = QtSignal()

    def __init__(self):
        super().__init__()
        self.sender = ir.LircSender()
        self.remotes_list = self._load()
        self._cats = None
        self.cands = []
        self.idx = 0
        self.stage = "test"
        self.match_cat = ""
        self.match_brand = ""
        self.found = None

    # ------------------------------------------------ storage
    def _load(self):
        try:
            with open(REMOTES_FILE) as f:
                return json.load(f)
        except (OSError, ValueError):
            return []

    def _save(self):
        os.makedirs(DATA_DIR, exist_ok=True)
        tmp = REMOTES_FILE + ".tmp"
        with open(tmp, "w") as f:
            json.dump(self.remotes_list, f, indent=1)
        os.replace(tmp, REMOTES_FILE)
        self.remotesChanged.emit()

    def _remote(self, rid):
        for r in self.remotes_list:
            if r["id"] == rid:
                return r
        return None

    # ------------------------------------------------ sending
    def _send_spec(self, spec, label=""):
        try:
            sig = ir.encode(spec)
        except ir.UnsupportedProtocol as e:
            self.message.emit("Unsupported IR protocol: %s" % e)
            return

        def work():
            try:
                self.sender.send(sig)
            except PermissionError:
                self.message.emit("No permission for /dev/lirc0 (log out and in again, or add yourself to the input group)")
            except FileNotFoundError:
                self.message.emit("/dev/lirc0 not found (IR driver not loaded)")
            except OSError as e:
                self.message.emit("IR send failed%s: %s" % (" (" + label + ")" if label else "", e))

        threading.Thread(target=work, daemon=True).start()

    # ------------------------------------------------ status
    @Slot(result="QVariantMap")
    def status(self):
        return {"db": os.path.isdir(DB_DIR), "dbPath": DB_DIR,
                "lirc": self.sender.available(), "writable": self.sender.writable()}

    # ------------------------------------------------ database browsing
    @Slot(result="QVariantList")
    def categories(self):
        if self._cats is None:
            cats = []
            if os.path.isdir(DB_DIR):
                for d in sorted(os.listdir(DB_DIR), key=str.lower):
                    p = os.path.join(DB_DIR, d)
                    if d.startswith((".", "_")) or not os.path.isdir(p):
                        continue
                    if has_ir_files(p):
                        m = cat_meta(d)
                        cats.append({"id": d, "name": m["title"], "ac": is_ac_category(d),
                                     "icon": m["icon"], "fallback": m["fallback"],
                                     "featured": m["rank"] < 50, "rank": m["rank"]})
            cats.sort(key=lambda x: (x["rank"], x["name"].lower()))
            seen = set()
            for c in cats:                     # never show two tiles with the same title
                if c["name"] in seen:
                    c["name"] = c["id"].replace("_", " ")
                    c["featured"] = False
                seen.add(c["name"])
            self._cats = cats
        return self._cats

    @Slot(str, result="QVariantMap")
    def brands(self, cat):
        """{"popular": [...], "all": [...], "other": "<label>" or ""}"""
        p = os.path.join(DB_DIR, cat)
        out = []
        if os.path.isdir(p):
            out = sorted((d for d in os.listdir(p)
                          if os.path.isdir(os.path.join(p, d)) and not d.startswith(".")),
                         key=str.lower)
        other = ""
        if is_ac_category(cat):
            if not any(b.lower() == "midea" for b in out):
                out.append("Midea")
                out.sort(key=str.lower)
            other = OTHER_AC
        popular = []
        for name in POPULAR.get(cat_meta(cat)["title"], []):
            n = _norm(name)
            hit = [b for b in out if _norm(b) == n] or [b for b in out if _norm(b).startswith(n)]
            if hit and hit[0] not in popular:
                popular.append(hit[0])
        return {"popular": popular, "all": out, "other": other}

    # ------------------------------------------------ matching wizard
    def _ac_encoder_cands(self, order):
        cands = []
        for pid in order:
            name = ir.AC_PROTOCOLS[pid][0]
            test = ("On, cool 24 °C", {"type": "acproto", "protocol": pid,
                                       "state": {"power": True, "mode": "cool", "temp": 24, "fan": "auto"}})
            conf = ("Cool 26 °C", {"type": "acproto", "protocol": pid,
                                   "state": {"power": True, "mode": "cool", "temp": 26, "fan": "auto"}})
            cands.append(Candidate("%s protocol" % name, test, conf, protocol=pid))
        return cands

    def _file_cands(self, cat, brand):
        base = os.path.join(DB_DIR, cat, brand)
        if not os.path.isdir(base):
            return []
        ac = is_ac_category(cat)
        files = []
        for root, _dirs, fs in os.walk(base):
            for f in fs:
                if f.lower().endswith(".ir"):
                    files.append(os.path.join(root, f))
        files.sort(key=str.lower)
        cands, seen = [], set()
        for path in files:
            buttons = ir.parse_ir_file(path)
            if not buttons:
                continue
            if ac:
                test = ir.find_key(buttons, ir.AC_TEST_KEYS, prefix_ok=("cool", "on"))
            else:
                test = ir.find_key(buttons, ir.POWER_KEYS, prefix_ok=("power",))
            if not test:
                continue
            sig = ir.signature(test[1])
            if sig in seen:
                continue
            seen.add(sig)
            if ac:
                conf = ir.find_key(buttons, ir.AC_CONFIRM_KEYS, prefix_ok=("heat", "cool", "off"),
                                   exclude=test[0])
            else:
                conf = ir.find_key(buttons, ir.CONFIRM_KEYS, exclude=test[0])
            label = os.path.splitext(os.path.basename(path))[0].replace("_", " ")
            cands.append(Candidate(label, test, conf, buttons=buttons))
        return cands

    @Slot(str, str, result="QVariantMap")
    def startMatch(self, cat, brand):
        self.match_cat, self.match_brand = cat, brand
        cands = []
        if is_ac_category(cat):
            if brand == OTHER_AC:
                cands = self._ac_encoder_cands(["coolix", "midea"])
            elif brand.lower() == "midea":
                cands = self._ac_encoder_cands(["midea", "coolix"]) + self._file_cands(cat, brand)
            else:
                cands = self._file_cands(cat, brand) + self._ac_encoder_cands(["coolix", "midea"])
        else:
            cands = self._file_cands(cat, brand)
        self.cands, self.idx, self.stage, self.found = cands, 0, "test", None
        return self.matchInfo()

    @Slot(result="QVariantMap")
    def matchInfo(self):
        ac = is_ac_category(self.match_cat)
        m = cat_meta(self.match_cat)
        info = {"total": len(self.cands), "index": self.idx + 1, "stage": self.stage,
                "ac": ac, "brand": self.match_brand, "done": False, "found": False,
                "label": "", "key": "", "keyCanon": "", "suggestName": "",
                "noun": m["noun"], "icon": m["icon"], "fallback": m["fallback"]}
        if self.found is not None:
            brand = self.match_brand if self.match_brand != OTHER_AC else "My"
            info.update(done=True, found=True, label=self.found.label,
                        suggestName="%s %s" % (brand, "AC" if ac else m["title"]))
            return info
        if self.idx >= len(self.cands):
            info.update(done=True)
            return info
        c = self.cands[self.idx]
        key = c.test if self.stage == "test" else c.confirm
        info.update(label=c.label, key=key[0] if key else "",
                    keyCanon=ir.canon(key[0]) if key and not c.protocol else "")
        return info

    @Slot()
    def sendTest(self):
        if self.found is not None or self.idx >= len(self.cands):
            return
        c = self.cands[self.idx]
        key = c.test if self.stage == "test" else c.confirm
        if key:
            self._send_spec(key[1], key[0])

    @Slot(bool, result="QVariantMap")
    def answer(self, worked):
        if self.found is not None or self.idx >= len(self.cands):
            return self.matchInfo()
        c = self.cands[self.idx]
        if self.stage == "test":
            if worked:
                if c.confirm:
                    self.stage = "confirm"
                else:
                    self.found = c
            else:
                self.idx += 1
        else:
            if worked:
                self.found = c
            else:
                self.idx += 1
                self.stage = "test"
        return self.matchInfo()

    @Slot(result="QVariantMap")
    def skipConfirm(self):
        if self.found is None and self.idx < len(self.cands):
            self.found = self.cands[self.idx]
        return self.matchInfo()

    @Slot(str, result="QVariantMap")
    def saveMatched(self, name):
        c = self.found
        if c is None:
            return {}
        r = {"id": uuid.uuid4().hex[:12], "name": name.strip() or c.label,
             "category": self.match_cat, "brand": self.match_brand, "source": c.label}
        if c.protocol:
            r.update(kind="ac", protocol=c.protocol,
                     state={"power": True, "mode": "cool", "temp": 24, "fan": "auto"})
        else:
            r.update(kind="file", buttons=[[n, s] for n, s in c.buttons])
        self.remotes_list.append(r)
        self._save()
        return self._summary(r)

    # ------------------------------------------------ saved remotes
    def _summary(self, r):
        m = cat_meta(r.get("category", ""))
        return {"id": r["id"], "name": r["name"], "kind": r["kind"],
                "category": r.get("category", ""), "source": r.get("source", ""),
                "type": m["title"], "icon": m["icon"], "fallback": m["fallback"]}

    @Slot(result="QVariantList")
    def remotes(self):
        return [self._summary(r) for r in self.remotes_list]

    @Slot(str)
    def deleteRemote(self, rid):
        self.remotes_list = [r for r in self.remotes_list if r["id"] != rid]
        self._save()

    @Slot(str, str)
    def renameRemote(self, rid, name):
        r = self._remote(rid)
        if r and name.strip():
            r["name"] = name.strip()
            self._save()

    @Slot(str, result="QVariantMap")
    def remoteButtons(self, rid):
        r = self._remote(rid)
        if not r or r["kind"] != "file":
            return {"keys": [], "extras": []}
        keys, extras, seen = [], [], set()
        for name, _spec in r["buttons"]:
            c = ir.canon(name)
            if c in SHOWN_KEYS and c not in seen:
                keys.append(c)
                seen.add(c)
            elif c not in SHOWN_KEYS:
                extras.append(name)
        return {"keys": keys, "extras": extras}

    @Slot(str, str)
    def pressKey(self, rid, key):
        """key = canonical name (from the fixed layout) or an original button name."""
        r = self._remote(rid)
        if not r or r["kind"] != "file":
            return
        for name, spec in r["buttons"]:
            if name == key:
                self._send_spec(spec, name)
                return
        for name, spec in r["buttons"]:
            if ir.canon(name) == key:
                self._send_spec(spec, name)
                return

    @Slot(str, result="QVariantMap")
    def acState(self, rid):
        r = self._remote(rid)
        return dict(r["state"]) if r and r["kind"] == "ac" else {}

    @Slot(str, str, "QVariant", result="QVariantMap")
    def acSet(self, rid, field, value):
        r = self._remote(rid)
        if not r or r["kind"] != "ac":
            return {}
        st = r["state"]
        if field == "power":
            st["power"] = bool(value)
        elif field == "temp":
            st["temp"] = max(ir.AC_TEMP_MIN, min(ir.AC_TEMP_MAX, int(value)))
            st["power"] = True
        elif field == "mode" and value in ir.AC_MODES:
            st["mode"] = value
            st["power"] = True
        elif field == "fan" and value in ir.AC_FANS:
            st["fan"] = value
            st["power"] = True
        self._send_spec({"type": "acproto", "protocol": r["protocol"], "state": dict(st)}, field)
        self._save()
        return dict(st)

    @Slot(str)
    def acResend(self, rid):
        r = self._remote(rid)
        if r and r["kind"] == "ac":
            self._send_spec({"type": "acproto", "protocol": r["protocol"], "state": dict(r["state"])})


QML_DIRS = ["/usr/lib/qt6/qml", "/usr/lib64/qt6/qml"]


def _have_qml_module(path):
    return any(os.path.isdir(os.path.join(d, path)) for d in QML_DIRS)


def setup_kde_look():
    """Use KDE's platform theme (colour scheme, icons, fonts) and KDE's Qt Quick style,
    also when started outside the Plasma session (e.g. from SSH)."""
    os.environ.setdefault("QT_QPA_PLATFORMTHEME", "kde")
    if not os.environ.get("QT_QUICK_CONTROLS_STYLE"):
        mobile = os.environ.get("QT_QUICK_CONTROLS_MOBILE") == "1" or \
            "mobile" in os.environ.get("XDG_SESSION_DESKTOP", "").lower() or \
            "mobile" in os.environ.get("DESKTOP_SESSION", "").lower()
        for style, path in ((("org.kde.breeze", "org/kde/breeze"), ("org.kde.desktop", "org/kde/desktop"))
                            if mobile else
                            (("org.kde.desktop", "org/kde/desktop"), ("org.kde.breeze", "org/kde/breeze"))):
            if _have_qml_module(path):
                os.environ["QT_QUICK_CONTROLS_STYLE"] = style
                break


def main():
    setup_kde_look()
    from PySide6.QtGui import QIcon
    from PySide6.QtWidgets import QApplication   # org.kde.desktop style needs a widgets app
    app = QApplication(sys.argv)
    if not QIcon.themeName() or QIcon.themeName() == "hicolor":
        QIcon.setThemeName("breeze-dark" if app.palette().window().color().lightness() < 128 else "breeze")
    app.setWindowIcon(QIcon.fromTheme("org.aston.irremote", QIcon(os.path.join(APP_DIR, "org.aston.irremote.svg"))))
    app.setApplicationName("aston-ir")
    app.setApplicationDisplayName("IR Remote")
    app.setDesktopFileName("org.aston.irremote")
    backend = Backend()
    engine = QQmlApplicationEngine()
    engine.rootContext().setContextProperty("backend", backend)
    engine.load(QUrl.fromLocalFile(os.path.join(APP_DIR, "main.qml")))
    if not engine.rootObjects():
        sys.exit(1)
    sys.exit(app.exec())


if __name__ == "__main__":
    main()
