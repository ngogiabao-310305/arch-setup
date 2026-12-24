#!/usr/bin/env python3
import configparser
import json
import os
import socket
import signal
import struct
import subprocess
import sys
from ctypes import CDLL
from datetime import datetime
from pathlib import Path
from tempfile import TemporaryDirectory

# Load the Wayland layer-shell shim before GTK loads libwayland-client.
CDLL("libgtk4-layer-shell.so.0")

import gi
gi.require_foreign("cairo")
import cairo

gi.require_version("Gdk", "4.0")
gi.require_version("Gtk", "4.0")
gi.require_version("Gtk4LayerShell", "1.0")

from gi.repository import Gdk, Gio, GLib, Gtk, Gtk4LayerShell

from dms_locale import SESSION_FILE, language_tags, translate as tr


DATA_HOME = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share")
DMS_SCHEME = DATA_HOME / "color-schemes/DMSDolphin.colors"
STATE_HOME = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state")
PANEL_POSITION = STATE_HOME / "hypr-capture-menu/position.json"
TOP = Gtk4LayerShell.Edge.TOP
RIGHT = Gtk4LayerShell.Edge.RIGHT
PALETTE_ROLES = {
    "panel": ("Window", "BackgroundNormal", "#211e25"),
    "text": ("Window", "ForegroundNormal", "#f2edf6"),
    "button": ("Button", "BackgroundNormal", "#383240"),
    "button_hover": ("Button", "BackgroundAlternate", "#4b4258"),
    "accent": ("Selection", "BackgroundNormal", "#d0bcff"),
    "accent_text": ("Selection", "ForegroundNormal", "#281a41"),
}

STYLE = """
window { background: transparent; }
.capture-panel {
    padding: 8px;
    background: @capture_panel;
    border: 4px solid @capture_accent;
    border-radius: 16px;
    color: @capture_text;
}
.capture-panel button {
    min-height: 32px;
    padding: 0 12px;
    border-radius: 10px;
    background: @capture_button;
    color: @capture_text;
}
.capture-panel button:hover { background: @capture_button_hover; }
.capture-panel button:disabled { opacity: 0.55; }
.capture-panel button:focus-visible {
    outline: 2px solid @capture_accent;
    outline-offset: 2px;
}
.capture-panel button.primary { background: @capture_accent; color: @capture_accent_text; }
.capture-panel button.primary:hover { background: mix(@capture_accent, @capture_accent_text, 0.10); }
.capture-panel .drag-handle {
    padding: 0 4px;
    color: @capture_text;
}
.capture-panel .status { padding: 0 6px; color: @capture_text; }
"""


def capture_stylesheet():
    scheme = configparser.ConfigParser(interpolation=None)
    try:
        scheme.read(DMS_SCHEME)
    except (OSError, ValueError, configparser.Error):
        scheme.clear()

    variables = []
    for role, (group, key, fallback) in PALETTE_ROLES.items():
        value = scheme.get("Colors:" + group, key, fallback="")
        try:
            red, green, blue = (int(channel) for channel in value.split(","))
            if not all(0 <= channel <= 255 for channel in (red, green, blue)):
                raise ValueError
            color = f"rgb({red}, {green}, {blue})"
        except ValueError:
            color = fallback
        variables.append(f"@define-color capture_{role} {color};")
    return ("\n".join(variables) + STYLE).encode()


def hypr_query(request):
    runtime = os.environ.get("XDG_RUNTIME_DIR")
    instance = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE")
    if not runtime or not instance:
        return None
    socket_path = Path(runtime) / "hypr" / instance / ".socket.sock"
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as ipc:
            ipc.settimeout(0.05)
            ipc.connect(str(socket_path))
            ipc.sendall(request)
            with ipc.makefile("rb") as response:
                return json.load(response)
    except (OSError, ValueError, TypeError, KeyError):
        return None


def cursor_position():
    cursor = hypr_query(b"j/cursorpos")
    return (cursor["x"], cursor["y"]) if cursor else None


def load_position():
    try:
        position = json.loads(PANEL_POSITION.read_text())
        return max(0, int(position["right"])), max(0, int(position["top"]))
    except (OSError, ValueError, TypeError, KeyError):
        return 12, 12


def notify(title, message=""):
    Gio.Subprocess.new(["notify-send", "-a", tr("Capture and record"), title, message],
                       Gio.SubprocessFlags.NONE)


def save_selection(data):
    # DMS can return a one-pixel strip when the two selection edges meet.
    if not data:
        return
    if len(data) < 24 or not data.startswith(b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR"):
        raise ValueError(tr("Invalid screenshot data"))
    width, height = struct.unpack_from(">II", data, 16)
    if min(width, height) <= 1:
        return

    pictures = GLib.get_user_special_dir(GLib.UserDirectory.DIRECTORY_PICTURES)
    folder = Path(pictures or Path.home() / "Pictures") / "Screenshots"
    folder.mkdir(parents=True, exist_ok=True)
    stamp = datetime.now().strftime("screenshot_%Y-%m-%d_%H-%M-%S")
    path = folder / (stamp + ".png")
    try:
        file = path.open("xb")
    except FileExistsError:
        path = folder / (stamp + datetime.now().strftime("_%f.png"))
        file = path.open("xb")
    with file:
        file.write(data)
    try:
        subprocess.run(["wl-copy", "--type", "image/png"], input=data, check=True,
                       timeout=3, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except (OSError, subprocess.SubprocessError):
        notify(tr("Screenshot saved"), str(path) + "\n" + tr("Could not copy to clipboard"))
        return
    # Let the notification handle Open independently of the capture toolbar.
    Gio.Subprocess.new([
        "sh", "-c", 'file=$1; shift; [ "$(notify-send "$@")" = open ] && exec xdg-open "$file"',
        "screenshot", str(path), "-a", "DMS", "-i", "camera-photo",
        "-A", "open=" + tr("Open"), tr("Screenshot captured"),
        path.name + "\n" + tr("Copied to clipboard"),
    ], Gio.SubprocessFlags.NONE)


class RecordingArea(Gtk.Window):
    """Keep a live region preview below the draggable capture toolbar."""

    def __init__(self, monitor, changed):
        super().__init__(decorated=False)
        self.changed = changed
        self.rect = None
        self.frame_only = False
        self.paused = False
        self.bounds = monitor.get_geometry()
        Gtk4LayerShell.init_for_window(self)
        Gtk4LayerShell.set_namespace(self, "hypr-record-area")
        Gtk4LayerShell.set_monitor(self, monitor)
        Gtk4LayerShell.set_layer(self, Gtk4LayerShell.Layer.TOP)
        Gtk4LayerShell.set_keyboard_mode(self, Gtk4LayerShell.KeyboardMode.NONE)
        Gtk4LayerShell.set_exclusive_zone(self, -1)
        for edge in (TOP, RIGHT, Gtk4LayerShell.Edge.BOTTOM, Gtk4LayerShell.Edge.LEFT):
            Gtk4LayerShell.set_anchor(self, edge, True)
        canvas = Gtk.DrawingArea()
        canvas.set_draw_func(self.draw_region)
        canvas.set_cursor_from_name("crosshair")
        self.set_child(canvas)
        drag = Gtk.GestureDrag()
        drag.set_button(Gdk.BUTTON_PRIMARY)
        drag.connect("drag-begin", self.begin)
        drag.connect("drag-update", self.resize_region)
        drag.connect("drag-end", self.finish)
        canvas.add_controller(drag)

    def begin(self, gesture, x, y):
        self.origin = round(x), round(y)
        self.rect = None
        self.changed(None)
        self.get_child().queue_draw()

    def resize_region(self, gesture, dx, dy):
        x, y = self.origin
        end_x = max(0, min(self.get_width(), round(x + dx)))
        end_y = max(0, min(self.get_height(), round(y + dy)))
        # Use even dimensions for the recorder's 4:2:0 encoder.
        w, h = abs(end_x - x) & ~1, abs(end_y - y) & ~1
        self.rect = (min(x, end_x), min(y, end_y), w, h) if w and h else None
        self.get_child().queue_draw()

    def finish(self, gesture, dx, dy):
        self.resize_region(gesture, dx, dy)
        if self.rect:
            x, y, w, h = self.rect
            self.changed((x + self.bounds.x, y + self.bounds.y, w, h))

    def full_screen(self):
        self.begin(None, 0, 0)
        self.finish(None, self.get_width(), self.get_height())

    def set_frame_only(self, enabled):
        # Keep the existing layer mapped so no entry animation crosses the crop.
        self.frame_only = enabled
        self.paused = False
        self.get_surface().set_input_region(cairo.Region() if enabled else None)
        self.get_child().queue_draw()

    def set_paused(self, paused):
        if self.paused != paused:
            self.paused = paused
            self.get_child().queue_draw()

    def draw_region(self, canvas, cr, width, height):
        if self.frame_only:
            x, y, w, h = self.rect
            # Both rings are entirely outside the encoded pixels.
            cr.set_antialias(cairo.ANTIALIAS_NONE)
            cr.set_fill_rule(cairo.FILL_RULE_EVEN_ODD)
            cr.rectangle(x - 4, y - 4, w + 8, h + 8)
            cr.rectangle(x, y, w, h)
            cr.set_source_rgba(0.06, 0.07, 0.09, 0.9)
            cr.fill()
            cr.rectangle(x - 3, y - 3, w + 6, h + 6)
            cr.rectangle(x, y, w, h)
            color = (1, 0.73, 0.1) if self.paused else (1, 0.18, 0.24)
            cr.set_source_rgb(*color)
            cr.fill()
            return
        cr.set_source_rgba(0, 0, 0, 0.38)
        cr.paint()
        if not self.rect:
            return
        x, y, w, h = self.rect
        cr.rectangle(x, y, w, h)
        cr.set_operator(cairo.OPERATOR_CLEAR)
        cr.fill_preserve()
        cr.set_operator(cairo.OPERATOR_OVER)
        cr.set_source_rgb(0.3, 0.8, 1)
        cr.set_line_width(2)
        cr.stroke()
        label = f"{w} × {h} px"
        cr.set_font_size(14)
        size = cr.text_extents(label).width + 20
        left = min(x, width - size)
        top = y - 30 if y >= 30 else min(y + h + 4, height - 26)
        cr.rectangle(left, top, size, 26)
        cr.set_source_rgba(0.04, 0.07, 0.12, 0.9)
        cr.fill()
        cr.move_to(left + 10, top + 18)
        cr.set_source_rgb(1, 1, 1)
        cr.show_text(label)


class CaptureMenu(Gtk.Application):
    def __init__(self):
        super().__init__(application_id="local.hyprland.CaptureMenu",
                         flags=Gio.ApplicationFlags.HANDLES_COMMAND_LINE)
        self.add_main_option("toggle-recording", 0, GLib.OptionFlags.NONE,
                             GLib.OptionArg.NONE, tr("Start or save a recording"), None)
        self.add_main_option("toggle-replay", 0, GLib.OptionFlags.NONE,
                             GLib.OptionArg.NONE, tr("Toggle replay"), None)
        self.add_main_option("save-replay", 0, GLib.OptionFlags.NONE,
                             GLib.OptionArg.NONE, tr("Save replay"), None)
        self.window = None
        self.replay = None
        self.replay_badge = None
        self.replay_session = None
        self.replay_stopping = False
        self.recorder_timer = 0
        self.cancelled_start = False
        self.selector = None
        self.selection_timer = 0
        self.record_mode = False
        self.area = None
        self.region = None
        self.recorder = None
        self.runtime = None
        self.output = None
        self.state = "idle"
        self.changing_pause = False
        self.panel_position = load_position()
        self.drag_origin = None
        self.language = ()

    def do_startup(self):
        Gtk.Application.do_startup(self)
        display = Gdk.Display.get_default()
        if display is None:
            return
        self.css = Gtk.CssProvider()
        self.css.load_from_data(capture_stylesheet())
        Gtk.StyleContext.add_provider_for_display(
            display, self.css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        if SESSION_FILE.parent.is_dir():
            self.locale_monitor = Gio.File.new_for_path(str(SESSION_FILE.parent)).monitor_directory(
                Gio.FileMonitorFlags.WATCH_MOVES, None)
            self.locale_monitor.connect("changed", self.locale_changed)
        if DMS_SCHEME.parent.is_dir():
            self.theme_monitor = Gio.File.new_for_path(str(DMS_SCHEME.parent)).monitor_directory(
                Gio.FileMonitorFlags.WATCH_MOVES, None)
            self.theme_monitor.connect("changed", self.theme_changed)

    def theme_changed(self, _monitor, file, other_file, _event):
        if any(item and item.get_path() == str(DMS_SCHEME) for item in (file, other_file)):
            self.css.load_from_data(capture_stylesheet())

    def locale_changed(self, _monitor, file, other_file, _event):
        if any(item and item.get_path() == str(SESSION_FILE) for item in (file, other_file)):
            if self.window and language_tags() != self.language:
                self.update_language()
            if self.replay_badge:
                self.replay_badge.get_child().set_label(tr("● Replay on"))

    def update_language(self):
        self.language = language_tags()
        self.window.set_title(tr("Capture and record"))
        self.drag_handle.set_tooltip_text(tr("Drag to move"))
        self.capture.set_label(tr("Capture"))
        self.record.set_label(tr("Record screen"))
        self.full.set_label(tr("Full screen"))
        self.start.set_label(tr("Start"))
        self.cancel.set_label(tr("Cancel"))
        self.save.set_label(tr("Save"))
        self.update_controls()

    def do_command_line(self, command_line):
        if Gdk.Display.get_default() is None:
            print(tr("Could not open the Wayland display."), file=sys.stderr)
            return 1
        options = command_line.get_options_dict()
        if options.contains("toggle-replay"):
            if self.replay:
                self.stop_replay()
            else:
                self.start_replay()
        elif options.contains("save-replay"):
            self.save_replay()
        elif options.contains("toggle-recording"):
            if self.state == "idle":
                self.stop_selection()
                self.record_mode = True
                self.open_menu()
                self.start_recording(full=True)
            elif self.state == "starting":
                self.cancel_start()
            elif self.state in ("recording", "paused"):
                self.save_recording()
        else:
            self.activate()
        return 0

    def do_activate(self):
        if self.selection_timer:
            self.stop_selection()
        elif self.window and self.window.get_visible():
            self.window.close()
        elif self.selector:
            self.stop_selection()
        elif self.state == "idle":
            self.take_screenshot()
        else:
            self.open_menu()

    def open_menu(self):
        if self.window is None:
            self.window = Gtk.ApplicationWindow(application=self, title=tr("Capture and record"))
            self.window.set_decorated(False)
            self.window.connect("close-request", self.close_menu)

            Gtk4LayerShell.init_for_window(self.window)
            Gtk4LayerShell.set_namespace(self.window, "hypr-capture-menu")
            Gtk4LayerShell.set_layer(self.window, Gtk4LayerShell.Layer.OVERLAY)
            Gtk4LayerShell.set_anchor(self.window, TOP, True)
            Gtk4LayerShell.set_anchor(self.window, RIGHT, True)
            self.place_panel(*self.panel_position)
            self.window.connect("map", self.clamp_after_map)

            keys = Gtk.EventControllerKey()
            keys.connect("key-pressed", self.handle_key)
            self.window.add_controller(keys)

            panel = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
            panel.add_css_class("capture-panel")
            self.window.set_child(panel)
            handle = Gtk.Image.new_from_icon_name("list-drag-handle-symbolic")
            handle.set_pixel_size(18)
            handle.set_tooltip_text(tr("Drag to move"))
            handle.set_cursor_from_name("grab")
            handle.add_css_class("drag-handle")
            panel.append(handle)
            self.drag_handle = handle
            drag = Gtk.GestureDrag()
            drag.set_button(Gdk.BUTTON_PRIMARY)
            drag.connect("drag-begin", self.begin_drag)
            drag.connect("drag-update", self.move_drag)
            drag.connect("drag-end", self.end_drag)
            handle.add_controller(drag)
            self.status = Gtk.Label()
            self.status.add_css_class("status")
            panel.append(self.status)
            self.capture = self.add_button(panel, tr("Capture"), self.take_screenshot)
            self.record = self.add_button(panel, tr("Record screen"), self.choose_recording)
            self.full = self.add_button(panel, tr("Full screen"), lambda: self.area.full_screen())
            self.start = self.add_button(panel, tr("Start"), self.start_recording)
            self.cancel = self.add_button(panel, tr("Cancel"), self.cancel_or_close)
            self.pause = self.add_button(panel, tr("Pause"), self.change_pause)
            self.save = self.add_button(panel, tr("Save"), self.save_recording)
            self.save.add_css_class("primary")
        self.update_language()
        self.window.present()
        if self.state == "idle":
            (self.start if self.record_mode else self.capture).grab_focus()

    def clamp_after_map(self, window):
        window.add_tick_callback(self.fit_panel)

    def fit_panel(self, window, _clock):
        self.place_panel(*self.panel_position)
        return GLib.SOURCE_REMOVE

    def place_panel(self, right, top):
        surface = self.window.get_surface()
        monitor = self.window.get_display().get_monitor_at_surface(surface) if surface else None
        if monitor:
            bounds = monitor.get_geometry()
            right = min(right, max(0, bounds.width - self.window.get_width()))
            top = min(top, max(0, bounds.height - self.window.get_height()))
        position = max(0, right), max(0, top)
        for edge, margin in zip((RIGHT, TOP), position):
            if Gtk4LayerShell.get_margin(self.window, edge) != margin:
                Gtk4LayerShell.set_margin(self.window, edge, margin)
        self.panel_position = position

    def begin_drag(self, gesture, _x, _y):
        cursor = cursor_position()
        if cursor is None:
            return
        self.drag_origin = cursor, self.panel_position
        gesture.get_widget().set_cursor_from_name("grabbing")

    def move_drag(self, _gesture, _dx, _dy):
        if self.drag_origin is None:
            return
        cursor = cursor_position()
        if cursor is None:
            return
        (start_x, start_y), (right, top) = self.drag_origin
        self.place_panel(round(right + start_x - cursor[0]), round(top + cursor[1] - start_y))

    def end_drag(self, gesture, dx, dy):
        if self.drag_origin is None:
            return
        initial_position = self.drag_origin[1]
        self.move_drag(gesture, dx, dy)
        self.drag_origin = None
        gesture.get_widget().set_cursor_from_name("grab")
        if self.panel_position != initial_position:
            right, top = self.panel_position
            try:
                PANEL_POSITION.parent.mkdir(parents=True, exist_ok=True)
                GLib.file_set_contents(str(PANEL_POSITION), json.dumps({"right": right, "top": top}).encode())
            except (OSError, GLib.Error) as error:
                print(tr("Could not save the capture panel position"), error, file=sys.stderr)

    @staticmethod
    def add_button(panel, label, action):
        button = Gtk.Button(label=label)
        button.connect("clicked", lambda _button: action())
        panel.append(button)
        return button

    def close_menu(self, window):
        if self.state != "idle":
            window.hide()
            return True
        self.stop_selection()
        self.window = None
        return False

    def handle_key(self, _controller, key, _code, _modifiers):
        if key == Gdk.KEY_Escape:
            self.cancel_or_close()
            return True
        return False

    def update_controls(self):
        idle = self.state == "idle"
        can_control = self.state in ("recording", "paused") and not self.changing_pause
        paused = self.state == "paused"
        if self.area and self.area.frame_only and self.state in ("recording", "paused"):
            self.area.set_paused(paused)
        for button in (self.capture, self.record):
            button.set_visible(idle)
        self.start.set_visible(idle and self.record_mode)
        self.full.set_visible(idle and self.area is not None)
        self.start.set_sensitive(self.region is not None)
        active, other = (self.record, self.capture) if self.record_mode else (self.capture, self.record)
        active.add_css_class("primary")
        other.remove_css_class("primary")
        self.cancel.set_visible(idle or self.state == "starting")
        for button in (self.pause, self.save):
            button.set_visible(not idle and self.state != "starting")
            button.set_sensitive(can_control)
        self.pause.set_label(tr("Resume recording") if paused else tr("Pause"))
        self.status.set_visible(not idle)
        self.status.set_label({
            "idle": "", "starting": tr("Starting…"), "recording": "● " + tr("Recording"),
            "paused": tr("Paused"), "saving": tr("Saving…"),
        }[self.state])
        keyboard_mode = Gtk4LayerShell.KeyboardMode.NONE
        if idle and not self.selector:
            keyboard_mode = Gtk4LayerShell.KeyboardMode.EXCLUSIVE
        elif self.state == "starting":
            keyboard_mode = Gtk4LayerShell.KeyboardMode.ON_DEMAND
        Gtk4LayerShell.set_keyboard_mode(self.window, keyboard_mode)

    def choose_recording(self):
        self.stop_selection()
        self.record_mode = True
        monitor = self.window.get_display().get_monitor_at_surface(self.window.get_surface())
        self.area = RecordingArea(monitor, self.region_changed)
        self.area.present()
        self.update_controls()

    def region_changed(self, rect):
        self.region = rect
        self.start.set_sensitive(rect is not None)
        if rect:
            self.start.grab_focus()

    def keep_controls_outside(self):
        x, y, w, h = self.area.rect
        sw, sh = self.area.get_width(), self.area.get_height()
        pw, ph = self.window.get_width(), self.window.get_height()
        right, top = self.panel_position
        if sw - right <= x or sw - right - pw >= x + w or top + ph <= y or top >= y + h:
            return
        if y >= ph + 8:
            self.place_panel(right, y - ph - 8)
        elif sh - y - h >= ph + 8:
            self.place_panel(right, y + h + 8)
        elif x >= pw + 8:
            self.place_panel(sw - x + 8, top)
        elif sw - x - w >= pw + 8:
            self.place_panel(0, top)

    def stop_selection(self):
        if self.area:
            self.area.destroy()
            self.area = None
            self.region = None
        if self.selection_timer:
            GLib.source_remove(self.selection_timer)
            self.selection_timer = 0
            self.release()
        if self.selector:
            selector, self.selector = self.selector, None
            selector.send_signal(signal.SIGTERM)

    def take_screenshot(self):
        if self.selector or self.selection_timer or self.state != "idle":
            return
        self.stop_selection()
        self.record_mode = False
        # Let DMS freeze the screen before mapping the toolbar above the selector.
        self.hold()
        if self.window:
            self.window.destroy()
            self.window = None
            self.selection_timer = GLib.timeout_add(120, self.start_selection)
        else:
            self.start_selection()

    def start_selection(self):
        self.selection_timer = 0
        try:
            self.selector = Gio.Subprocess.new([
                "dms", "screenshot", "--no-confirm", "--reset", "--stdout", "--format", "png",
                "--no-file", "--no-clipboard", "--no-notify",
            ], Gio.SubprocessFlags.STDOUT_PIPE)
        except GLib.Error as error:
            notify(tr("Could not open the screenshot selector"), error.message)
            self.open_menu()
            self.release()
            return GLib.SOURCE_REMOVE
        self.selector.communicate_async(None, None, self.selection_finished)
        GLib.timeout_add(25, self.show_when_ready, self.selector, GLib.get_monotonic_time() + 800000)
        return GLib.SOURCE_REMOVE

    def show_when_ready(self, selector, deadline):
        if selector is not self.selector:
            return GLib.SOURCE_REMOVE
        layers = hypr_query(b"j/layers") or {}
        ready = any(layer.get("namespace") in ("dms-screenshot", "dms:screenshot")
                    and str(layer.get("pid")) == selector.get_identifier()
                    for monitor in layers.values()
                    for layer in monitor.get("levels", {}).get("3", []))
        if not ready and GLib.get_monotonic_time() < deadline:
            return GLib.SOURCE_CONTINUE
        self.open_menu()
        return GLib.SOURCE_REMOVE

    def selection_finished(self, selector, result):
        current = selector is self.selector
        if current:
            self.selector = None
            if self.window:
                self.window.destroy()
                self.window = None
        try:
            ok, output, _ = selector.communicate_finish(result)
            if current and ok and selector.get_successful() and output:
                save_selection(output.get_data())
        except (GLib.Error, OSError, ValueError) as error:
            if current:
                notify(tr("Could not save screenshot"), str(error))
        finally:
            self.release()

    @staticmethod
    def focused_monitor():
        monitors = json.loads(subprocess.check_output(
            ["hyprctl", "-j", "monitors"], text=True, timeout=3))
        monitor = next((entry["name"] for entry in monitors if entry["focused"]), None)
        if monitor is None:
            raise ValueError(tr("Hyprland has no focused display."))
        return monitor

    def start_recording(self, full=False):
        if self.state != "idle" or (not full and self.region is None):
            return
        self.state = "starting"
        self.cancelled_start = False
        self.update_controls()
        if self.area:
            if not full:
                self.keep_controls_outside()
                self.area.set_frame_only(True)
            else:
                self.area.hide()
            # Let the compositor remove selection shading before the first frame.
            self.recorder_timer = GLib.timeout_add(260, self.launch_recorder, full)
        else:
            self.launch_recorder(full)

    def launch_recorder(self, full):
        self.recorder_timer = 0
        try:
            if full:
                source = ["-w", self.focused_monitor()]
            else:
                x, y, w, h = self.region
                source = ["-w", "region", "-region", f"{w}x{h}+{x}+{y}"]
            folder = Path.home() / "Videos" / "Recordings"
            folder.mkdir(parents=True, exist_ok=True)
            self.output = folder / datetime.now().strftime("%Y-%m-%d_%H-%M-%S_%f.mp4")
            self.runtime = TemporaryDirectory(prefix="hypr-capture-", dir=GLib.get_user_runtime_dir())
            self.socket = Path(self.runtime.name) / "gsr.sock"
            self.recorder = Gio.Subprocess.new(
                ["gpu-screen-recorder", *source, "-f", "60", "-a", "default_output",
                 "-o", str(self.output), "-ipc", str(self.socket)],
                Gio.SubprocessFlags.STDOUT_SILENCE | Gio.SubprocessFlags.STDERR_PIPE)
        except (GLib.Error, OSError, ValueError, subprocess.SubprocessError) as error:
            self.clear_runtime()
            self.state = "idle"
            if self.area:
                self.area.present()
                self.area.set_frame_only(False)
            self.update_controls()
            notify(tr("Could not start recording"), str(error))
            return GLib.SOURCE_REMOVE

        if full:
            self.stop_selection()
        self.recorder.communicate_utf8_async(None, None, self.recording_finished)
        GLib.timeout_add(80, self.wait_for_recorder)
        self.recorder_timer = GLib.timeout_add_seconds(12, self.recording_start_timeout)
        return GLib.SOURCE_REMOVE

    def hide_start_timer(self):
        if self.recorder_timer:
            GLib.source_remove(self.recorder_timer)
            self.recorder_timer = 0

    def cancel_or_close(self):
        if self.state == "starting":
            self.cancel_start()
        else:
            self.window.close()

    def cancel_start(self):
        if self.state == "starting" and not self.cancelled_start:
            self.cancelled_start = True
            if self.recorder:
                self.recorder.force_exit()
            else:
                self.hide_start_timer()
                self.state = "idle"
                self.window.close()

    def recording_start_timeout(self):
        self.recorder_timer = 0
        if self.state == "starting" and not self.cancelled_start:
            notify(tr("Could not start recording"), tr("The recorder did not respond in time."))
            self.cancel_start()
        return GLib.SOURCE_REMOVE

    def wait_for_recorder(self):
        if self.state != "starting" or self.cancelled_start:
            return GLib.SOURCE_REMOVE
        if not self.socket.is_socket():
            return GLib.SOURCE_CONTINUE
        self.hide_start_timer()
        self.state = "recording"
        self.update_controls()
        return GLib.SOURCE_REMOVE

    def change_pause(self):
        paused = self.state == "recording"
        self.changing_pause = True
        self.update_controls()
        self.send_recording_command(
            ["set-paused", "true" if paused else "false"], "paused" if paused else "recording")

    def save_recording(self):
        if self.changing_pause:
            return
        previous_state = self.state
        self.state = "saving"
        self.update_controls()
        self.send_recording_command(["stop"], previous_state)

    def send_recording_command(self, command, next_state):
        recorder = self.recorder

        def command_failed(message):
            if self.state == "saving":
                self.state = next_state
            self.changing_pause = False
            self.update_controls()
            notify(tr("Could not control the recording"), message)

        def command_finished(process, result):
            if self.recorder is not recorder:
                return
            try:
                _, _stdout, stderr = process.communicate_utf8_finish(result)
            except GLib.Error as error:
                command_failed(error.message)
                return
            if not process.get_successful():
                command_failed(stderr.strip())
                return
            if command[0] == "set-paused":
                self.state = next_state
                self.changing_pause = False
                self.update_controls()

        try:
            control = Gio.Subprocess.new(
                ["gsr-cli", "-ipc", str(self.socket), *command],
                Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_PIPE)
            control.communicate_utf8_async(None, None, command_finished)
        except GLib.Error as error:
            command_failed(error.message)

    def clear_runtime(self):
        if self.runtime:
            self.runtime.cleanup()
            self.runtime = None

    def recording_finished(self, process, result):
        self.hide_start_timer()
        try:
            _, _stdout, stderr = process.communicate_utf8_finish(result)
            if self.cancelled_start:
                return
            if process.get_successful() and self.output.is_file() and self.output.stat().st_size:
                notify(tr("Recording saved"), str(self.output))
            else:
                details = "\n".join(stderr.strip().splitlines()[-3:])
                notify(tr("Could not save the recording"), details or tr("The recorder exited without creating a video."))
        except (GLib.Error, OSError) as error:
            if not self.cancelled_start:
                notify(tr("Could not save the recording"), str(error))
        finally:
            self.stop_selection()
            self.clear_runtime()
            self.recorder = None
            self.changing_pause = False
            self.state = "idle"
            self.window.close()


    @staticmethod
    def login_session():
        bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
        device = bus.call_sync(
            "org.freedesktop.login1", "/org/freedesktop/login1",
            "org.freedesktop.login1.Manager", "GetSessionByPID",
            GLib.Variant("(u)", (os.getpid(),)), GLib.VariantType.new("(o)"),
            Gio.DBusCallFlags.NONE, 1000, None).unpack()[0]
        return Gio.DBusProxy.new_sync(
            bus, Gio.DBusProxyFlags.DO_NOT_AUTO_START, None, "org.freedesktop.login1",
            device, "org.freedesktop.login1.Session", None)

    @staticmethod
    def session_unlocked(session):
        locked = session.get_cached_property("LockedHint")
        return locked is not None and not locked.unpack()

    def start_replay(self):
        try:
            session = self.login_session()
            if not self.session_unlocked(session):
                notify(tr("Replay is disabled"), tr("Unlock the session before starting replay."))
                return
            monitor = self.focused_monitor()
            folder = Path.home() / "Videos/Replays"
            folder.mkdir(parents=True, exist_ok=True)
            self.replay = Gio.Subprocess.new(
                ["gpu-screen-recorder", "-w", monitor, "-f", "60", "-a", "default_output",
                 "-c", "mp4", "-r", "60", "-o", str(folder)],
                Gio.SubprocessFlags.STDOUT_SILENCE | Gio.SubprocessFlags.STDERR_PIPE)
        except (GLib.Error, OSError, ValueError, subprocess.SubprocessError) as error:
            notify(tr("Could not start recording"), str(error))
            return

        self.hold()
        self.replay_stopping = False
        self.replay_session = session
        self.replay_session.connect("g-properties-changed", self.replay_session_changed)
        self.replay.communicate_utf8_async(None, None, self.replay_finished)
        if not self.session_unlocked(session):
            self.stop_replay()
            return

        badge = Gtk.ApplicationWindow(application=self)
        badge.set_decorated(False)
        Gtk4LayerShell.init_for_window(badge)
        Gtk4LayerShell.set_namespace(badge, "hypr-replay-indicator")
        Gtk4LayerShell.set_layer(badge, Gtk4LayerShell.Layer.OVERLAY)
        Gtk4LayerShell.set_keyboard_mode(badge, Gtk4LayerShell.KeyboardMode.NONE)
        for edge in (Gtk4LayerShell.Edge.BOTTOM, Gtk4LayerShell.Edge.RIGHT):
            Gtk4LayerShell.set_anchor(badge, edge, True)
            Gtk4LayerShell.set_margin(badge, edge, 12)
        button = Gtk.Button(label=tr("● Replay on"))
        button.add_css_class("capture-panel")
        button.set_tooltip_text(tr("Stop replay"))
        button.connect("clicked", lambda _button: self.stop_replay())
        badge.set_child(button)
        self.replay_badge = badge
        badge.present()

    def replay_session_changed(self, session, _changed, _invalidated):
        if not self.session_unlocked(session):
            self.stop_replay()

    def stop_replay(self):
        if self.replay and not self.replay_stopping:
            self.replay_stopping = True
            self.replay.send_signal(signal.SIGINT)
            replay = self.replay
            def ensure_stopped():
                if self.replay is replay:
                    replay.force_exit()
                return GLib.SOURCE_REMOVE
            GLib.timeout_add_seconds(3, ensure_stopped)

    def save_replay(self):
        if self.replay and not self.replay_stopping and self.session_unlocked(self.replay_session):
            self.replay.send_signal(signal.SIGUSR1)
            notify(tr("Saving replay…"), str(Path.home() / "Videos/Replays"))
        else:
            notify(tr("Replay is disabled"), tr("Press Super+Alt+P to enable replay first"))

    def replay_finished(self, process, result):
        try:
            _, _stdout, stderr = process.communicate_utf8_finish(result)
            if not self.replay_stopping and not process.get_successful():
                notify(tr("Could not start recording"), "\n".join(stderr.strip().splitlines()[-3:]))
        except GLib.Error as error:
            if not self.replay_stopping:
                notify(tr("Could not start recording"), error.message)
        finally:
            if self.replay_badge:
                self.replay_badge.destroy()
                self.replay_badge = None
            self.replay_session = None
            self.replay = None
            self.replay_stopping = False
            self.release()


if __name__ == "__main__":
    sys.exit(CaptureMenu().run(sys.argv))
