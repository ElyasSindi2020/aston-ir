# aston-ir

IR remote app (Python + Kirigami) for Linux phones with an IR blaster
exposed as a LIRC transmitter (`/dev/lirc0`), first written for the
OnePlus 12R on Nura (postmarketOS).

- Pairing wizard: device type → brand → "did it react?" until the right code set is found.
- Codes from [Flipper-IRDB](https://github.com/Lucaslhm/Flipper-IRDB) (CC0-1.0),
  looked up in `$IRDB_PATH`, then `~/.local/share/aston-ir/Flipper-IRDB`,
  then `/usr/share/flipper-irdb`.
- Full-state air-conditioner remote with Midea and Coolix encoders.
- Saved remotes: `~/.local/share/aston-ir/remotes.json`.

Dependencies: Python 3, PySide6, Kirigami, Qt Quick.

    make check                         # protocol self test
    make DESTDIR=/tmp/x PREFIX=/usr install

License: GPL-3.0-or-later.
