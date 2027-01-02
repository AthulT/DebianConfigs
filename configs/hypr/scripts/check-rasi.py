#!/usr/bin/env python3
"""Read-only preflight for DebianConfigs' RASI subset, not a Rofi emulator."""
from pathlib import Path
import re
import sys

# Tokenize comments/strings before delimiters, so a literal "//", ";" or
# brace inside a string cannot be mistaken for syntax. No shell expansion.
TOKEN = re.compile(
    r'(?P<space>\s+)|(?P<comment>/\*.*?\*/|//[^\n]*)|'
    r'(?P<string>"(?:\\.|[^"\\\n])*")|'
    r'(?P<at>@[A-Za-z_][\w-]*)|(?P<hash>#[\w-]+)|'
    r'(?P<number>[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[A-Za-z]+|%)?)|'
    r'(?P<word>[A-Za-z_][\w.-]*)|(?P<symbol>[{}\[\]():;,*+/-])',
    re.S,
)
PROFILES = ("mocha", "dune", "hyprland")
ACTIVE_IMPORT = "~/.config/hypr-local/active-theme/rofi-colors.rasi"


def tokenize(path):
    text = path.read_text(encoding="utf-8")
    pos = 0
    tokens = []
    while pos < len(text):
        found = TOKEN.match(text, pos)
        if not found:
            line = text.count("\n", 0, pos) + 1
            raise ValueError(f"{path}:{line}: unsupported or incomplete RASI token")
        if found.lastgroup not in ("space", "comment"):
            tokens.append((found.lastgroup, found.group(), text.count("\n", 0, pos) + 1))
        pos = found.end()
    return tokens


class Parser:
    def __init__(self, path, root, palette, stack=()):
        self.path = path.resolve(strict=True)
        self.root = root.resolve(strict=True)
        self.palette = palette.resolve(strict=True)
        if not self.path.is_relative_to(self.root) and self.path != self.palette:
            raise ValueError(f"RASI import outside managed files: {path}")
        if self.path in stack:
            raise ValueError(f"Circular RASI import: {self.path}")
        self.stack = (*stack, self.path)
        self.tokens = tokenize(self.path)
        self.pos = 0
        self.definitions = set()
        self.references = []

    def fail(self, message):
        line = self.tokens[self.pos][2] if self.pos < len(self.tokens) else (
            self.tokens[-1][2] if self.tokens else 1)
        raise ValueError(f"{self.path}:{line}: {message}")

    def peek(self):
        return self.tokens[self.pos][1] if self.pos < len(self.tokens) else None

    def take(self, expected=None, kind=None):
        if self.pos >= len(self.tokens):
            self.fail(f"unexpected end; expected {expected or kind or 'token'}")
        token = self.tokens[self.pos]
        if (expected is not None and token[1] != expected) or (kind and token[0] != kind):
            self.fail(f"expected {expected or kind}, got {token[1]}")
        self.pos += 1
        return token

    def import_file(self):
        directive = self.take(kind="at")[1]
        if directive != "@import":
            self.fail(f"unsupported directive {directive}; extend the RASI checker if needed")
        name = self.take(kind="string")[1][1:-1]
        if name == ACTIVE_IMPORT:
            path = self.palette
        else:
            if not name or Path(name).is_absolute() or "\\" in name or name.startswith("~"):
                self.fail(f"unsupported RASI import {name}")
            path = self.path.parent / name
        if not path.is_file():
            self.fail(f"missing RASI import {name}")
        child = Parser(path, self.root, self.palette, self.stack)
        child.parse()
        self.definitions.update(child.definitions)
        self.references.extend(child.references)
        if self.peek() == ";":
            self.take(";")

    def value(self):
        # Values may be strings, CSS-like dimensions/lists and functions.
        # This checks structure and references, not all native property types.
        stack = []
        count = 0
        while self.peek() != ";":
            kind, value, line = self.take()
            if value in ("{", "}", ":"):
                self.fail(f"unexpected {value}; possible missing semicolon")
            if value in ("[", "("):
                stack.append("]" if value == "[" else ")")
            elif value in ("]", ")"):
                if not stack or stack.pop() != value:
                    self.fail(f"unmatched {value}")
            elif kind == "at":
                self.references.append((value[1:], self.path, line))
            elif kind == "hash" and not re.fullmatch(r"#[0-9A-Fa-f]{3,4}|#[0-9A-Fa-f]{6}|#[0-9A-Fa-f]{8}", value):
                self.fail(f"invalid hexadecimal colour {value}")
            count += 1
        if stack or not count:
            self.fail("unclosed or empty property value")
        self.take(";")

    def block(self):
        # Existing RASI widget selectors (including selected.normal and *).
        count = 0
        while self.peek() != "{":
            kind, value, _ = self.take()
            if kind not in ("word", "hash") and value not in ("*", ","):
                self.fail(f"invalid widget selector {value}")
            count += 1
        if not count:
            self.fail("empty widget selector")
        self.take("{")
        while self.peek() != "}":
            name = self.take(kind="word")[1]
            self.take(":")
            self.value()
            self.definitions.add(name)
        self.take("}")

    def parse(self):
        while self.peek() is not None:
            if self.peek().startswith("@"):
                self.import_file()
            else:
                self.block()

    def check(self):
        self.parse()
        for name, path, line in self.references:
            if name not in self.definitions:
                raise ValueError(f"{path}:{line}: undefined RASI reference @{name}")


def validate(configs, active_file, active):
    configs = configs.resolve(strict=True)
    rofi = configs / "rofi"
    catalog = configs / "themes/catalog"
    if active not in PROFILES:
        raise ValueError(f"No valid active Rofi theme: {active}")
    selected = catalog / active / "rofi-colors.rasi"
    if active_file.resolve(strict=True) != selected.resolve(strict=True):
        raise ValueError(f"Live Rofi palette is not the selected repository palette: {active_file}")
    paths = [rofi / "config.rasi", *sorted((rofi / "themes").glob("*.rasi"))]
    if not (rofi / "themes/config-centre.rasi").is_file():
        raise ValueError("Missing configuration-centre RASI theme")
    for profile in PROFILES:
        palette = catalog / profile / "rofi-colors.rasi"
        Parser(palette, rofi, palette).check()
        for p in paths:
            Parser(p, rofi, palette).check()
    print(f"PASS: RASI syntax, imports and references in {len(paths)} files across all three themes")


if __name__ == "__main__":
    try:
        if len(sys.argv) != 4:
            raise ValueError("usage: check-rasi.py CONFIGS ACTIVE_PALETTE ACTIVE_PROFILE")
        validate(Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3])
    except (OSError, ValueError, RecursionError) as exc:
        print(f"RASI preflight: {exc}", file=sys.stderr)
        sys.exit(1)
