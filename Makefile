PREFIX ?= /usr
DESTDIR ?=
APPDIR = $(PREFIX)/share/aston-ir

all:

check:
	python3 irproto.py --selftest

install:
	install -Dm755 aston-ir $(DESTDIR)$(PREFIX)/bin/aston-ir
	install -Dm644 -t $(DESTDIR)$(APPDIR) irremote.py irproto.py main.qml org.aston.irremote.svg
	install -Dm644 -t $(DESTDIR)$(APPDIR)/icons icons/*.svg
	install -Dm644 org.aston.irremote.svg $(DESTDIR)$(PREFIX)/share/icons/hicolor/scalable/apps/org.aston.irremote.svg
	install -Dm644 -t $(DESTDIR)$(PREFIX)/share/applications org.aston.irremote.desktop
	install -Dm644 -t $(DESTDIR)$(PREFIX)/share/metainfo org.aston.irremote.metainfo.xml
	install -Dm644 -t $(DESTDIR)$(PREFIX)/lib/udev/rules.d 70-aston-ir-lirc.rules

.PHONY: all check install
