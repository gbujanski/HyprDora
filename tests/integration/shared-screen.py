"""Captures the nested session as a screen sharing portal does, frame by frame, and says what a region of it showed.

Usage: shared-screen.py output|workspace SECONDS X Y WIDTH HEIGHT

The first frame is what the region looks like with nothing over it; "ready" is printed once it is there. After
SECONDS one line says what the later frames had in its place, any of: "same", the region as it was; "black",
pixels painted over; "seen", pixels of anything else. Under the black one even line, a pixel high, does not count:
while the pop-ups' window changes its size, Hyprland's box can end a pixel above the window's border
(docs/quirks.md, Hyprland). No program at hand captures a workspace, so this speaks
the Wayland protocol itself.
"""

import array
import mmap
import os
import select
import socket
import struct
import sys
import time

DISPLAY = 1
EVERYTHING = 1
# Every fourth pixel of a row is enough to see a text's card.
STEP = 4
BLACK = b"\0\0\0"


class Wayland:
    """A connection to the compositor: objects by number, and the events that came for them."""

    def __init__(self):
        self.socket = socket.socket(socket.AF_UNIX)
        self.socket.connect(os.path.join(os.environ["XDG_RUNTIME_DIR"], os.environ["WAYLAND_DISPLAY"]))
        self.last = DISPLAY
        self.data = b""
        self.events = []

    def new(self):
        """The next object's number: the compositor wants them used in the order they are given."""
        self.last += 1
        return self.last

    def send(self, target, opcode, *args, fd=None):
        body = b""
        for arg in args:
            if isinstance(arg, str):
                text = arg.encode() + b"\0"
                body += struct.pack("=I", len(text)) + text + b"\0" * (-len(text) % 4)
            else:
                body += struct.pack("=I", arg)
        message = struct.pack("=II", target, (8 + len(body)) << 16 | opcode) + body
        if fd is None:
            self.socket.sendall(message)
        else:
            self.socket.sendmsg([message], [(socket.SOL_SOCKET, socket.SCM_RIGHTS, array.array("i", [fd]))])

    def read(self, deadline):
        """Waits for the next event: (object, opcode, body), or None at the deadline."""
        while not self.events:
            left = deadline - time.monotonic()
            if left <= 0 or not select.select([self.socket], [], [], left)[0]:
                return None
            got = self.socket.recv(65536)
            if not got:
                sys.exit("the compositor closed the connection")
            self.data += got
            while len(self.data) >= 8:
                target, word = struct.unpack_from("=II", self.data)
                size = word >> 16
                if len(self.data) < size:
                    break
                self.events.append((target, word & 0xFFFF, self.data[8:size]))
                self.data = self.data[size:]
        event = self.events.pop(0)
        if event[0] == DISPLAY and event[1] == 0:
            sys.exit(f"protocol error: {event[2]!r}")
        return event

    def roundtrip(self):
        """All events up to the compositor's answer to a request made now."""
        done = self.new()
        self.send(DISPLAY, 0, done)
        events = []
        while (event := self.read(time.monotonic() + 5)) is not None:
            if event[0] == done:
                return events
            events.append(event)
        sys.exit("no answer from the compositor")


def text_at(body, offset):
    size = struct.unpack_from("=I", body, offset)[0]
    return body[offset + 4 : offset + 3 + size].decode()


def capture_source(wayland, bind, kind):
    if kind == "output":
        output = bind("wl_output", 1)
        manager = bind("ext_output_image_capture_source_manager_v1", 1)
        source = wayland.new()
        wayland.send(manager, 0, source, output)
        return source
    manager = bind("ext_workspace_manager_v1", 1)
    # The active workspace: its handle comes with the manager's event 1, its state with the handle's event 3.
    active = [
        target
        for target, opcode, body in wayland.roundtrip() + wayland.roundtrip()
        if target != manager and target >= 0xFF000000 and opcode == 3 and struct.unpack("=I", body)[0] & 1
    ]
    if not active:
        sys.exit("no active workspace")
    manager = bind("hyprland_workspace_image_capture_source_manager_v1", 1)
    source = wayland.new()
    wayland.send(manager, 0, source, active[0], EVERYTHING)
    return source


def describe(frame, rows, before, seen):
    """Draws the first frame with anything seen as text, as a failure in CI leaves no picture to look at."""
    print(f"frame {frame}, rows {seen[0]} to {seen[-1]}: . as before, # black, o seen; a row's first colour", file=sys.stderr)
    for row, (now, then) in enumerate(zip(rows, before)):
        marks = ["." if a == b else "#" if a == BLACK else "o" for a, b in zip(now, then)]
        colour = next((a[::-1].hex() for a, mark in zip(now, marks) if mark == "o"), "")
        print(f"{row:4} {''.join(marks)} {colour}", file=sys.stderr)


def main():
    kind, seconds = sys.argv[1], float(sys.argv[2])
    x, y, width, height = map(int, sys.argv[3:7])

    wayland = Wayland()
    registry = wayland.new()
    wayland.send(DISPLAY, 1, registry)
    names = {}
    for target, opcode, body in wayland.roundtrip():
        if target == registry and opcode == 0:
            names[text_at(body, 4)] = struct.unpack_from("=I", body)[0]

    def bind(interface, version):
        if interface not in names:
            sys.exit(f"the compositor has no {interface}")
        number = wayland.new()
        wayland.send(registry, 0, names[interface], interface, version, number)
        return number

    shm = bind("wl_shm", 1)
    source = capture_source(wayland, bind, kind)
    manager = bind("ext_image_copy_capture_manager_v1", 1)
    session = wayland.new()
    wayland.send(manager, 0, session, source, 0)
    size = None
    formats = []
    for target, opcode, body in wayland.roundtrip() + wayland.roundtrip():
        if target == session and opcode == 0:
            size = struct.unpack("=II", body)
        if target == session and opcode == 1:
            formats += struct.unpack("=I", body)
    if size is None:
        sys.exit("the compositor offers no picture")

    stride = size[0] * 4
    memory = os.memfd_create("frame")
    os.ftruncate(memory, stride * size[1])
    picture = mmap.mmap(memory, stride * size[1])
    pool = wayland.new()
    wayland.send(shm, 0, pool, stride * size[1], fd=memory)
    buffer = wayland.new()
    wayland.send(pool, 0, buffer, 0, *size, stride, formats[0])

    def region():
        rows = []
        for row in range(y, y + height):
            start = row * stride + x * 4
            line = picture[start : start + width * 4]
            rows.append([line[i : i + 3] for i in range(0, len(line), 4 * STEP)])
        return rows

    def capture(deadline):
        """Takes the next frame, which comes once something on it changes: whether one came."""
        frame = wayland.new()
        wayland.send(session, 0, frame)
        wayland.send(frame, 1, buffer)
        wayland.send(frame, 2, 0, 0, *size)
        wayland.send(frame, 3)
        while (event := wayland.read(deadline)) is not None:
            if event[0] == frame and event[1] == 3:
                wayland.send(frame, 0)
                return True
            if event[0] == frame and event[1] == 4:
                sys.exit(f"a frame failed: {event[2]!r}")
        return False

    if not capture(time.monotonic() + 5):
        sys.exit("no first frame")
    before = region()
    print("ready", flush=True)

    found, most, edges, frames = set(), 0, 0, 0
    deadline = time.monotonic() + seconds
    while capture(deadline):
        frames += 1
        rows = region()
        changed = [row for row in range(height) if rows[row] != before[row]]
        seen = [row for row in changed if any(now not in (then, BLACK) for now, then in zip(rows[row], before[row]))]
        if len(seen) == 1 and seen[0] > 0 and len(set(rows[seen[0]])) == 1 and set(rows[seen[0] - 1]) == {BLACK}:
            edges += 1
            seen = []
        if seen and most == 0:
            describe(frames, rows, before, seen)
        most = max(most, len(seen))
        found.add("seen" if seen else "black" if changed else "same")
    print(*sorted(found), flush=True)
    print(f"{kind}: {frames} frames, at most {most} rows seen, {edges} with the border alone", file=sys.stderr)


main()
