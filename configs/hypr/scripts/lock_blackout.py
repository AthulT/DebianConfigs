#!/usr/bin/env python3
"""Temporary black pixels on secondary LOCKED outputs via Hyprland CTM v2.

Only Unix sockets and fixed-size protocol values are used. No DRM/I2C access,
shell commands, external Python modules or privileges. Protocol reference:
https://wayland.app/protocols/hyprland-ctm-control-v1
"""
import os
from pathlib import Path
import socket
import struct
import time

CTM = "hyprland_ctm_control_manager_v1"


def uint(*values):
    return struct.pack("=" + "I" * len(values), *values)


def string(value):
    data = value.encode("utf-8") + b"\0"
    return uint(len(data)) + data + b"\0" * (-len(data) % 4)


def read_string(data, offset):
    length, = struct.unpack_from("=I", data, offset)
    start = offset + 4
    end = start + length
    if not length or end > len(data) or data[end - 1] != 0:
        raise ValueError("Invalid Wayland string")
    return data[start:end - 1].decode("utf-8"), start + (length + 3) // 4 * 4


class CTMClient:
    def __init__(self, path=None):
        self.socket = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.socket.settimeout(2)
        self.next_id = 2
        self.registry = self.new_id()
        self.manager = None
        self.globals = {}
        self.outputs = {}  # registry global -> (object ID, advertised name)
        self.blocked = False
        self.completed = set()
        try:
            if path is None:
                display = os.environ.get("WAYLAND_DISPLAY", "wayland-0")
                path = Path(os.environ["XDG_RUNTIME_DIR"]) / display
            self.socket.connect(str(path))
            self.send(1, 1, uint(self.registry))  # wl_display.get_registry
            self.refresh()
        except BaseException:
            self.close()
            raise

    def new_id(self):
        value = self.next_id
        self.next_id += 1
        return value

    def send(self, obj, opcode, data=b""):
        self.socket.sendall(uint(obj, ((8 + len(data)) << 16) | opcode) + data)

    def recv_exact(self, amount, deadline):
        data = bytearray()
        while len(data) < amount:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise TimeoutError("Wayland response timed out")
            self.socket.settimeout(remaining)
            part = self.socket.recv(amount - len(data))
            if not part:
                raise ConnectionError("Wayland compositor disconnected")
            data.extend(part)
        return bytes(data)

    def event(self, deadline):
        obj, header = struct.unpack("=II", self.recv_exact(8, deadline))
        size, opcode = header >> 16, header & 0xFFFF
        if size < 8 or size % 4:
            raise ValueError("Invalid Wayland event size")
        data = self.recv_exact(size - 8, deadline)
        if obj == 1 and opcode == 0:  # wl_display.error
            reason, _ = read_string(data, 8)
            raise RuntimeError("Wayland protocol error: " + reason)
        if obj == self.registry:
            if opcode == 0:
                name, = struct.unpack_from("=I", data)
                interface, offset = read_string(data, 4)
                version, = struct.unpack_from("=I", data, offset)
                self.globals[name] = (interface, version)
            elif opcode == 1:
                name, = struct.unpack("=I", data)
                self.globals.pop(name, None)
                if name in self.outputs:
                    output, _ = self.outputs.pop(name)
                    self.send(output, 0)  # wl_output.release
            return
        if obj == self.manager and opcode == 0:  # v2 blocked
            self.blocked = True
            return
        for global_id, (output, _) in list(self.outputs.items()):
            if obj == output:
                if opcode == 4:  # wl_output.name, since v4
                    name, _ = read_string(data, 0)
                    self.outputs[global_id] = (output, name)
                return
        # The only remaining live client-created objects are sync callbacks.
        # wl_display.delete_id (object 1, event 1) is intentionally ignored.
        if obj != 1 and opcode == 0:
            self.completed.add(obj)

    def sync(self):
        callback = self.new_id()
        self.socket.settimeout(2)
        self.send(1, 0, uint(callback))
        deadline = time.monotonic() + 2
        while callback not in self.completed:
            self.event(deadline)
        self.completed.remove(callback)

    def bind(self, global_id, interface, version):
        obj = self.new_id()
        self.send(self.registry, 0, uint(global_id) + string(interface) + uint(version, obj))
        return obj

    def refresh(self):
        self.sync()
        added = False
        for global_id, (interface, version) in list(self.globals.items()):
            if interface == "wl_output" and version >= 4 and global_id not in self.outputs:
                self.outputs[global_id] = (self.bind(global_id, interface, 4), "")
                added = True
        if added:
            self.sync()
        return {name: obj for obj, name in self.outputs.values() if name}

    def capabilities(self):
        return {"ctm_v2": any(interface == CTM and v >= 2
                              for interface, v in self.globals.values()),
                "outputs": sorted(self.refresh())}

    def apply_black(self, names, primary):
        outputs = self.refresh()
        if primary in names or primary not in outputs:
            raise RuntimeError("Cannot verify a visible primary lock output")
        if not set(names) <= set(outputs):
            return set(names) - set(outputs)
        if self.manager is None:
            versions = [(g, v) for g, (interface, v) in self.globals.items() if interface == CTM]
            candidate = next((g for g, v in versions if v >= 2), None)
            if candidate is None:
                raise RuntimeError("Hyprland per-output CTM v2 unavailable")
            self.manager = self.bind(candidate, CTM, 2)
            self.sync()
        if self.blocked:
            raise RuntimeError("Another application owns Hyprland CTM")
        outputs = self.refresh()
        if primary not in outputs:
            raise RuntimeError("Primary lock output disappeared")
        missing = set(names) - set(outputs)
        if missing:
            return missing
        # Unspecified outputs retain identity. Only secondary lock outputs
        # receive the all-zero, nonnegative matrix (black pixels).
        for name in sorted(set(names) & set(outputs)):
            self.send(self.manager, 0, uint(outputs[name], *([0] * 9)))
        self.send(self.manager, 1)  # commit
        self.sync()
        return missing

    def close(self):
        if self.manager is not None:
            try:
                self.send(self.manager, 2)  # destroy: restore identity
            except OSError:
                pass
            self.manager = None
        self.socket.close()

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.close()
