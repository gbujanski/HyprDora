"""Records a test machine's screen while it starts and types texts on its own keyboard, for tools/vm.sh record.

The frames go to FOLDER as SECONDS.ppm, counted from the start of the recording; frames the same as the one
before are left out. The first text is typed FIRST_TEXT seconds in, each next one NEXT_TEXT seconds later: what
the screen shows cannot say when, as the machine's splash is sometimes black while it asks.

Usage: vm-record.py MONITOR_SOCKET FOLDER SECONDS, the texts on standard input, one a line, of letters, digits
and the characters in KEYS
"""

import socket
import sys
import time
from pathlib import Path

FIRST_TEXT = 9
NEXT_TEXT = 6
KEYS = {"-": "minus", ".": "dot", " ": "spc", "_": "shift-minus", "!": "shift-1"}


def key(char):
    """QEMU's name of the key that types a character, on a US or Polish layout."""
    return KEYS.get(char, f"shift-{char.lower()}" if char.isupper() else char)


def monitor(path, command):
    """Sends QEMU's monitor a command; its answer is not needed."""
    with socket.socket(socket.AF_UNIX) as s:
        s.settimeout(2)
        s.connect(path)
        time.sleep(0.02)
        s.sendall(f"{command}\n".encode())
        time.sleep(0.1)


def press(path, name):
    """Presses a key, trying again while the monitor is busy: a password with a key missing opens nothing."""
    for _ in range(10):
        try:
            monitor(path, f"sendkey {name}")
            return
        except OSError:
            time.sleep(0.2)
    sys.exit("QEMU's monitor does not answer")


def main():
    path, folder, seconds = sys.argv[1], Path(sys.argv[2]), float(sys.argv[3])
    texts = [[key(c) for c in line] for line in sys.stdin.read().splitlines()]
    start = time.monotonic()
    due = FIRST_TEXT
    last = None
    while (now := time.monotonic() - start) < seconds or texts:
        frame = folder / f"{now:06.2f}.ppm"
        try:
            monitor(path, f"screendump {frame}")
        except OSError:
            # The monitor is not there for the first moments, nor once the machine is gone.
            if now > seconds:
                sys.exit("QEMU's monitor does not answer")
            time.sleep(0.2)
            continue
        if texts and now >= due:
            for name in [*texts.pop(0), "ret"]:
                press(path, name)
            due = now + NEXT_TEXT
        time.sleep(0.1)
        if not frame.exists():
            continue
        picture = frame.read_bytes()
        if picture == last:
            frame.unlink()
        last = picture


main()
