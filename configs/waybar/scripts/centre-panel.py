#!/usr/bin/python3
"""Waybar bell state using the native SwayNC session D-Bus API."""
import argparse
import json
import signal
import sys
from dataclasses import dataclass

BUS = "org.erikreider.swaync.cc"
OBJECT = "/org/erikreider/swaync/cc"
NOTIFICATIONS = "/org/freedesktop/Notifications"
NOTI_IFACE = "org.freedesktop.Notifications"
BELL = "󰂚"
BELL_DOT = "󱅫"


@dataclass
class Bell:
    count: int = 0
    opened: bool = False
    dnd: bool = False
    inhibited: bool = False
    unread: bool = False
    initialized: bool = False

    def update(self, count, dnd, opened, inhibited, *, event=True, dismissed=False):
        old = (self.count, self.dnd, self.opened, self.inhibited)
        new = (count, dnd, opened, inhibited)
        if count == 0 or opened:
            self.unread = False
        elif not self.initialized or count > self.count:
            self.unread = True
        elif event and old == new and not dismissed and not inhibited:
            # SwayNC also emits SubscribeV2 for a replacement at the same count.
            # Inhibitor and dismissal events can be count-neutral too.
            self.unread = True
        self.count, self.dnd, self.opened, self.inhibited = new
        self.initialized = True

    def payload(self):
        classes = ["unread" if self.unread else "seen" if self.count else "empty"]
        if self.dnd or self.inhibited:
            classes.append("quiet")
        tooltip = (
            f"{self.count} notification{'s' if self.count != 1 else ''}"
            + (" · New" if self.unread else "")
            + (" · Do Not Disturb" if self.dnd else "")
            + (" · Inhibited" if self.inhibited else "")
        )
        return {
            "text": (BELL_DOT if self.unread else BELL) if self.count else "",
            "class": classes,
            "tooltip": tooltip,
        }


def proxy_call(proxy, method, params=None):
    from gi.repository import Gio
    return proxy.call_sync(method, params, Gio.DBusCallFlags.NO_AUTO_START, 2000, None)


def make_proxy():
    from gi.repository import Gio
    return Gio.DBusProxy.new_for_bus_sync(
        Gio.BusType.SESSION,
        Gio.DBusProxyFlags.DO_NOT_AUTO_START,
        None, BUS, OBJECT, BUS, None,
    )



class Watch:
    def __init__(self):
        from gi.repository import Gio, GLib
        self.GLib = GLib
        self.loop = GLib.MainLoop()
        self.bell = Bell()
        self.proxy = make_proxy()
        self.owner = None
        self.dismissed = False
        self.last = None
        self.proxy.connect("g-signal", self.signal_received)
        self.proxy.connect("notify::g-name-owner", self.owner_changed)
        self.proxy.get_connection().signal_subscribe(
            BUS, NOTI_IFACE, "NotificationClosed", NOTIFICATIONS,
            None, Gio.DBusSignalFlags.NONE, self.closed
        )
        self.owner_changed()
        GLib.timeout_add_seconds(2, self.maintenance)
        for sig in (signal.SIGTERM, signal.SIGINT):
            GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, sig, self.stop)

    def emit(self):
        payload = self.bell.payload()
        if payload != self.last:
            print(json.dumps(payload, ensure_ascii=False), flush=True)
            self.last = payload

    def owner_changed(self, *_):
        owner = self.proxy.get_name_owner()
        if owner == self.owner and self.bell.initialized:
            return
        self.owner = owner
        self.bell = Bell()
        self.dismissed = False
        if owner:
            try:
                # The actual version exposes (dnd, visible, count, inhibited).
                (dnd, opened, count, inhibited), = proxy_call(
                    self.proxy, "GetSubscribeData"
                ).unpack()
                self.bell.update(count, dnd, opened, inhibited, event=False)
            except self.GLib.Error as exc:
                print(f"centre-panel: {exc}", file=sys.stderr)
        self.emit()

    def closed(self, *_):
        self.dismissed = True
        self.GLib.idle_add(self.clear_dismissed)

    def clear_dismissed(self):
        self.dismissed = False
        return False

    def signal_received(self, _proxy, sender, name, args):
        if name != "SubscribeV2" or sender != self.owner:
            return
        count, dnd, opened, inhibited = args.unpack()
        self.bell.update(count, dnd, opened, inhibited, dismissed=self.dismissed)
        self.dismissed = False
        self.emit()

    def maintenance(self):
        if self.owner != self.proxy.get_name_owner() or not self.bell.initialized:
            self.owner_changed()
        return True

    def stop(self, *_):
        self.loop.quit()
        return False

    def run(self):
        self.loop.run()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("watch",))
    parser.parse_args()
    Watch().run()


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(f"centre-panel: {exc}", file=sys.stderr)
        sys.exit(1)
