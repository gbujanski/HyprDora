"""The wallpaper, drawn on the background layer of every monitor.

It is drawn here rather than by the shell, so it stays while the shell restarts. Each monitor gets the image
decoded at its own size in pixels and cropped to cover it, in a buffer that Hyprland copies and gives back;
the image is then let go, so this process keeps no copy. GdkPixbuf decodes through glycin, in a sandboxed
process of its own.

Decoding takes a good part of a second, at sign-in longer, so each monitor's pixels are kept in the cache
folder, named after the image (its path, time of change and size) and the monitor's size in pixels. At the next
sign-in they are read from there, and GdkPixbuf is not even loaded; it is imported only where an image is
decoded. Another image, size or scale is decoded once and kept; a monitor's pixels from before are removed
when it draws others, and those of monitors no longer plugged in when the wallpaper changes.

While an application keeps the computer awake (hyprdora_portal.idle), each surface holds an idle inhibitor.

The bindings for the layer protocol, hyprdora_portal.protocol.wlr_layer_shell_unstable_v1, are written by
pywayland's scanner when the package is built (tools/portal-protocols.sh).
"""

import hashlib
import json
import mmap
import os
import sys
from pathlib import Path

import gi

gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GLib
from pywayland.client import Display
from pywayland.protocol.fractional_scale_v1 import WpFractionalScaleManagerV1
from pywayland.protocol.idle_inhibit_unstable_v1 import ZwpIdleInhibitManagerV1
from pywayland.protocol.viewporter import WpViewporter
from pywayland.protocol.wayland import WlCompositor, WlOutput, WlShm

from .protocol.wlr_layer_shell_unstable_v1 import ZwlrLayerShellV1

DEFAULT = "/usr/share/hyprdora/assets/hyprdora-wallpaper.jpg"
NAMESPACE = "hyprdora-wallpaper"
BACKGROUND_LAYER = 0
# Anchored to all four edges with no size of its own, the surface gets the whole monitor.
ALL_EDGES = 15
# The surface keeps the whole monitor rather than moving aside for the bar's exclusive zone.
IGNORE_ZONES = -1
XRGB8888 = 1
# preferred_scale comes in 120ths.
SCALE_UNIT = 120
# EXIF orientations that turn the picture by a quarter, so its width and height swap.
QUARTER_TURNS = {5, 6, 7, 8}


def configured():
    """Reads the wallpaper chosen in the shell's settings.

    Returns:
        Its path, or HyprDora's default when none is chosen or the settings cannot be read.
    """
    folder = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
    try:
        chosen = json.loads((folder / "hyprdora" / "settings.json").read_text()).get("wallpaper")
    except (OSError, ValueError, AttributeError):
        return DEFAULT
    return chosen if isinstance(chosen, str) and chosen.startswith("/") else DEFAULT


def cache_folder():
    """Returns the folder of the monitors' pixels."""
    return Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "hyprdora" / "wallpaper"


def cache_name(path, width, height):
    """Names an image's pixels at a size, so that another file at the same path is decoded anew.

    Returns:
        The file name in the cache folder, or None when the image is not there.
    """
    try:
        info = os.stat(path)
    except OSError:
        return None
    key = f"{path}\0{info.st_mtime_ns}\0{info.st_size}\0{width}x{height}"
    return hashlib.sha256(key.encode()).hexdigest()[:24] + ".xrgb"


def frame(path, width, height):
    """Gives an image's pixels at a size, from the cache, or decoded and kept there.

    Returns:
        The pixels and their file name in the cache folder, or (None, None) when the image cannot be read.
    """
    name = cache_name(path, width, height)
    if name is None:
        return None, None
    file = cache_folder() / name
    try:
        data = file.read_bytes()
        # Raw pixels, never interpreted: a file cut short is decoded again.
        if len(data) == width * height * 4:
            return data, name
    except OSError:
        pass
    data = pixels(path, width, height)
    if data is None:
        return None, None
    try:
        file.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        part = file.with_suffix(".part")
        part.write_bytes(data)
        part.replace(file)
    except OSError as error:
        print(f"hyprdora-portal: wallpaper cache: {error}", file=sys.stderr)
    return data, name


def pixels_readable(path):
    """Tells whether a file is an image GdkPixbuf can read, without decoding it."""
    from gi.repository import GdkPixbuf

    info = GdkPixbuf.Pixbuf.get_file_info(path)
    return info is not None and info[0] is not None


def pixels(path, width, height):
    """Decodes an image scaled and cropped to cover a size, in the byte order wl_shm's XRGB8888 takes.

    Args:
        path: image file.
        width: width in pixels.
        height: height in pixels.

    Returns:
        width * height * 4 bytes, or None when the file is not an image that can be read.
    """
    from gi.repository import GdkPixbuf

    if not pixels_readable(path):
        return None
    _format, image_width, image_height = GdkPixbuf.Pixbuf.get_file_info(path)
    try:
        # A photo keeps the camera's orientation in its EXIF data, which only a decoded image tells; a tiny
        # one is enough to read it.
        orientation = GdkPixbuf.Pixbuf.new_from_file_at_scale(path, 16, 16, True).get_option("orientation")
        turned = orientation is not None and int(orientation) in QUARTER_TURNS
        if turned:
            image_width, image_height = image_height, image_width
        scale = max(width / image_width, height / image_height)
        scaled_width = max(width, round(image_width * scale))
        scaled_height = max(height, round(image_height * scale))
        if turned:
            scaled_width, scaled_height = scaled_height, scaled_width
        image = GdkPixbuf.Pixbuf.new_from_file_at_scale(path, scaled_width, scaled_height, False).apply_embedded_orientation()
    except GLib.Error as error:
        print(f"hyprdora-portal: wallpaper {path}: {error.message}", file=sys.stderr)
        return None
    left = (image.get_width() - width) // 2
    top = (image.get_height() - height) // 2
    stride, channels, source = image.get_rowstride(), image.get_n_channels(), image.get_pixels()
    data = bytearray(width * height * 4)
    row = bytearray(width * 4)
    for y in range(height):
        start = (top + y) * stride + left * channels
        line = source[start : start + width * channels]
        # Blue, green, red and an unused byte; an alpha channel is dropped, as the background is opaque.
        row[0::4] = line[2::channels]
        row[1::4] = line[1::channels]
        row[2::4] = line[0::channels]
        data[y * width * 4 : (y + 1) * width * 4] = row
    return data


class Monitor:
    """The wallpaper's surface on one monitor."""

    def __init__(self, wallpaper, output):
        self.wallpaper = wallpaper
        self.output = output
        self.size = None
        self.scale = SCALE_UNIT
        self.drawn = None
        # The name of its pixels in the cache folder.
        self.cached = None
        # Buffers Hyprland has not given back yet, with their memory, kept so their release still arrives.
        self.pending = {}
        self.surface = wallpaper.compositor.create_surface()
        self.viewport = wallpaper.viewporter.get_viewport(self.surface)
        self.inhibitor = None
        self.fractional = None
        if wallpaper.fractional is not None:
            self.fractional = wallpaper.fractional.get_fractional_scale(self.surface)
            self.fractional.dispatcher["preferred_scale"] = self.on_scale
        self.layer = wallpaper.layer_shell.get_layer_surface(self.surface, output, BACKGROUND_LAYER, NAMESPACE)
        self.layer.set_anchor(ALL_EDGES)
        self.layer.set_exclusive_zone(IGNORE_ZONES)
        self.layer.set_size(0, 0)
        self.layer.dispatcher["configure"] = self.on_configure
        self.layer.dispatcher["closed"] = lambda _layer: self.wallpaper.forget(self)
        self.surface.commit()
        self.keep_awake(wallpaper.awake)

    def keep_awake(self, awake):
        """Holds an idle inhibitor on the surface, or lets go of it."""
        if awake and self.inhibitor is None:
            self.inhibitor = self.wallpaper.idle_inhibit.create_inhibitor(self.surface)
        elif not awake and self.inhibitor is not None:
            self.inhibitor.destroy()
            self.inhibitor = None

    def on_configure(self, layer, serial, width, height):
        layer.ack_configure(serial)
        self.size = (width, height)
        self.draw()

    def on_scale(self, _fractional, scale):
        self.scale = scale
        self.draw()

    def draw(self):
        """Draws the wallpaper at the monitor's size and scale, unless it is already there.

        The same path counts as another image once its file has changed.
        """
        if self.size is None or 0 in self.size:
            return
        width, height = self.size
        pixel_width = round(width * self.scale / SCALE_UNIT)
        pixel_height = round(height * self.scale / SCALE_UNIT)
        wanted = (cache_name(self.wallpaper.path, pixel_width, pixel_height), pixel_width, pixel_height)
        if wanted == self.drawn:
            return
        # A chosen image deleted since is replaced by HyprDora's default.
        data, name = frame(self.wallpaper.path, pixel_width, pixel_height)
        if data is None:
            data, name = frame(DEFAULT, pixel_width, pixel_height)
        if data is None:
            return
        previous, self.cached = self.cached, name
        if previous not in (None, name):
            self.wallpaper.drop(previous)
        fd = os.memfd_create("hyprdora-wallpaper", os.MFD_CLOEXEC)
        try:
            os.ftruncate(fd, len(data))
            buffer_map = mmap.mmap(fd, len(data))
            buffer_map[:] = data
            pool = self.wallpaper.shm.create_pool(fd, len(data))
            buffer = pool.create_buffer(0, pixel_width, pixel_height, pixel_width * 4, XRGB8888)
            pool.destroy()
        finally:
            os.close(fd)
        del data

        def on_release(released):
            self.pending.pop(released, None)
            released.destroy()
            buffer_map.close()

        buffer.dispatcher["release"] = on_release
        self.pending[buffer] = buffer_map
        self.surface.attach(buffer, 0, 0)
        self.viewport.set_destination(width, height)
        self.surface.damage_buffer(0, 0, pixel_width, pixel_height)
        self.surface.commit()
        self.drawn = wanted

    def destroy(self):
        for buffer, buffer_map in self.pending.items():
            buffer.destroy()
            buffer_map.close()
        self.pending.clear()
        self.keep_awake(False)
        self.layer.destroy()
        if self.fractional is not None:
            self.fractional.destroy()
        self.viewport.destroy()
        self.surface.destroy()


class Wallpaper:
    """Draws the wallpaper on every monitor, those plugged in later too, for as long as Hyprland runs."""

    def __init__(self, path, on_lost):
        """Connects to Hyprland and draws the wallpaper.

        Args:
            path: image to show; HyprDora's default is drawn when it cannot be read.
            on_lost: called when the connection to Hyprland ends, with whether it failed rather than closed, as
                Hyprland closes it when the session ends.

        Raises:
            ValueError: when Hyprland cannot be reached or lacks a protocol the wallpaper needs.
        """
        self.path = path
        self.on_lost = on_lost
        self.monitors = {}
        self.outputs = {}
        # Whether an application keeps the computer awake.
        self.awake = False
        self.compositor = self.shm = self.layer_shell = self.viewporter = self.idle_inhibit = self.fractional = None
        self.started = False
        self.display = Display()
        self.display.connect()
        # Kept, as the registry tells of monitors plugged in later.
        self.registry = self.display.get_registry()
        self.registry.dispatcher["global"] = self.on_global
        self.registry.dispatcher["global_remove"] = self.on_global_remove
        self.display.roundtrip()
        if None in (self.compositor, self.shm, self.layer_shell, self.viewporter, self.idle_inhibit):
            raise ValueError("the compositor lacks wl_shm, wlr-layer-shell, wp_viewporter or idle-inhibit")
        for name, output in self.outputs.items():
            self.monitors[name] = Monitor(self, output)
        self.started = True
        self.display.flush()
        GLib.unix_fd_add_full(GLib.PRIORITY_DEFAULT, self.display.get_fd(), GLib.IOCondition.IN | GLib.IOCondition.HUP | GLib.IOCondition.ERR, self.on_ready)

    def on_global(self, registry, name, interface, version):
        if interface == "wl_compositor":
            self.compositor = registry.bind(name, WlCompositor, min(version, 4))
        elif interface == "wl_shm":
            self.shm = registry.bind(name, WlShm, 1)
        elif interface == "zwlr_layer_shell_v1":
            self.layer_shell = registry.bind(name, ZwlrLayerShellV1, min(version, 4))
        elif interface == "wp_viewporter":
            self.viewporter = registry.bind(name, WpViewporter, 1)
        elif interface == "zwp_idle_inhibit_manager_v1":
            self.idle_inhibit = registry.bind(name, ZwpIdleInhibitManagerV1, 1)
        elif interface == "wp_fractional_scale_manager_v1":
            self.fractional = registry.bind(name, WpFractionalScaleManagerV1, 1)
        elif interface == "wl_output":
            self.outputs[name] = registry.bind(name, WlOutput, min(version, 3))
            # A monitor plugged in later; at the start, all are set up once every global is known.
            if self.started:
                self.monitors[name] = Monitor(self, self.outputs[name])

    def on_global_remove(self, _registry, name):
        monitor = self.monitors.pop(name, None)
        if monitor is not None:
            monitor.destroy()
        output = self.outputs.pop(name, None)
        if output is not None:
            output.release()

    def drop(self, name):
        """Removes pixels from the cache folder that no monitor shows any more."""
        if all(monitor.cached != name for monitor in self.monitors.values()):
            (cache_folder() / name).unlink(missing_ok=True)

    def forget(self, monitor):
        """Replaces a monitor's surface that Hyprland closed, while the monitor is still there."""
        for name, known in list(self.monitors.items()):
            if known is monitor:
                del self.monitors[name]
                if name in self.outputs:
                    self.monitors[name] = Monitor(self, self.outputs[name])
        monitor.destroy()

    def on_ready(self, _fd, condition):
        if condition & (GLib.IOCondition.HUP | GLib.IOCondition.ERR):
            return self.lost("the connection ended", failed=False)
        try:
            self.display.dispatch(block=True)
        except RuntimeError as error:
            return self.lost(str(error), failed=True)
        self.display.flush()
        return GLib.SOURCE_CONTINUE

    def lost(self, reason, failed):
        print(f"hyprdora-portal: wallpaper: Hyprland: {reason}", file=sys.stderr)
        self.on_lost(failed)
        return GLib.SOURCE_REMOVE

    def keep_awake(self, awake):
        """Keeps the computer from going idle, on every monitor, or lets it again.

        Args:
            awake: whether an application asks for it.
        """
        self.awake = awake
        for monitor in self.monitors.values():
            monitor.keep_awake(awake)
        self.display.flush()

    def show(self, path):
        """Shows another image on every monitor.

        Args:
            path: absolute path of an image.

        Returns:
            Whether the image can be read and is shown.
        """
        if not path.startswith("/") or not pixels_readable(path):
            return False
        self.path = path
        for monitor in list(self.monitors.values()):
            monitor.draw()
        self.display.flush()
        # Also those of monitors unplugged since, which would show the old image.
        shown = {monitor.cached for monitor in self.monitors.values()}
        try:
            for file in cache_folder().iterdir():
                if file.name not in shown:
                    file.unlink(missing_ok=True)
        except OSError:
            pass
        return True
