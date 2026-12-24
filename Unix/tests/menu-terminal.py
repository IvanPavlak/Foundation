#!/usr/bin/env python3
"""A stand-in terminal for the menu suites: runs a bash script on a pty, presses keys, changes the
window's size and prints what came of it. It answers cursor position requests and rewraps its lines
on a resize, as Terminal, iTerm2 and WezTerm do.

Usage: menu-terminal.py WIDTHxHEIGHT STEP... -- BASH-SCRIPT [ARGUMENT...]

A STEP is `key NAMES` (up down left right home end pageup pagedown tab enter space escape backspace
ctrl-c ctrl-d ctrl-u ctrl-w ctrl-z, or alt-X; several, separated by commas, arrive at once), `type TEXT`, `split
TEXT` (one byte at a time, with a pause), `size WIDTHxHEIGHT`, `signal NAME` (to the script and its
children), `show` (prints the screen, and whether Ctrl+Z is on), or, as the first step only, `mute` (cursor
requests get no answer), `late` (an answer after 1.1 seconds), `typed` (the menu is expected to be
answered by typing only) or `keep-cursor-line` (a resize leaves the line with the cursor as it is, as
the terminal of VS Code does). A step waits for the menu's next finished frame or the script's end.

Prints `status N`, `requests N` (how often the cursor was asked for), `terminal restored` or `terminal changed: WHAT`, one `out VALUE` per line of the script's stdout and
one `screen LINE` per line the terminal holds, the scrollback included."""

import faulthandler
import fcntl
import os
import pty
import re
import select
import signal
import struct
import sys
import tempfile
import termios
import time
import unicodedata

KEYS = {
    "up": "\x1b[A", "down": "\x1b[B", "right": "\x1b[C", "left": "\x1b[D",
    "home": "\x1b[H", "end": "\x1b[F", "pageup": "\x1b[5~", "pagedown": "\x1b[6~",
    "tab": "\t", "enter": "\r", "space": " ", "escape": "\x1b", "backspace": "\x7f",
    "ctrl-c": "\x03", "ctrl-d": "\x04", "ctrl-u": "\x15", "ctrl-w": "\x17", "ctrl-z": "\x1a",
}
LIMIT = 20


def changes(before, after):
    """The terminal settings that differ, as `NAME OLD NEW`. PENDIN is left out: BSD and macOS set it
    themselves when line input comes back, and clear it with the next read."""
    names = ["iflag", "oflag", "cflag", "lflag", "ispeed", "ospeed"]
    pending = getattr(termios, "PENDIN", 0x20000000 if sys.platform == "darwin" else 0)
    result = []
    for name, old, new in zip(names, before, after):
        if name == "lflag":
            old, new = old & ~pending, new & ~pending
        if old != new:
            result.append("%s %#x %#x" % (name, old, new))
    result += ["cc[%d] %r %r" % (at, old, new) for at, (old, new) in enumerate(zip(before[6], after[6])) if old != new]
    return result


def cells(character):
    if unicodedata.combining(character) or character in "\u200b\u200d\ufe0f":
        return 0
    return 2 if unicodedata.east_asian_width(character) in "WF" else 1


class Screen:
    """Rows of [cells, wrapped]; a cell is a character, or '' behind a wide one."""

    def __init__(self, width, height):
        self.width, self.height = width, height
        self.rows = [[[], False]]
        self.top = self.row = self.column = 0
        self.waiting = False  # the cursor stands behind the last column
        self.rest = ""
        self.frames = 0
        self.requests = 0
        self.keep_cursor_line = False

    def line_feed(self):
        self.row += 1
        while self.row >= len(self.rows):
            self.rows.append([[], False])
        self.top = max(self.top, self.row - self.height + 1)

    def put(self, character):
        size = cells(character)
        if size == 0:
            row = self.rows[self.row][0]
            at = self.column if self.waiting else min(self.column, len(row)) - 1
            if at >= 0:
                row[at] = row[at] + character
            return
        if self.waiting or self.column + size > self.width:
            self.rows[self.row][1] = True
            self.line_feed()
            self.column = 0
            self.waiting = False
        row = self.rows[self.row][0]
        row.extend([" "] * (self.column + size - len(row)))
        row[self.column] = character
        if size == 2:
            row[self.column + 1] = ""
        self.column += size
        if self.column >= self.width:
            self.column = self.width - 1
            self.waiting = True

    def feed(self, text):
        """Takes output in; returns what the terminal answers."""
        text = self.rest + text
        self.rest = ""
        answer = ""
        at = 0
        while at < len(text):
            character = text[at]
            if character == "\x1b":
                match = re.compile(r"\x1b\[([?0-9;]*)([A-Za-z])").match(text, at)
                if not match:
                    self.rest = text[at:]
                    break
                at = match.end()
                answer += self.control(match.group(1), match.group(2))
                continue
            at += 1
            if character == "\r":
                self.column = 0
                self.waiting = False
            elif character == "\n":
                self.line_feed()
                self.waiting = False
            else:
                self.put(character)
        return answer

    def control(self, value, name):
        if name == "A":
            self.row = max(self.top, self.row - int(value or 1))
            self.waiting = False
        elif name == "J":
            if self.row == self.top and self.column == 0 and any(row for row, _ in self.rows[self.top:]):
                # As tmux: a window cleared from its first cell moves into the scrollback.
                self.rows[-1][1] = False
                self.top = self.row = len(self.rows)
                self.rows.append([[], False])
                return ""
            row = self.rows[self.row]
            row[0] = row[0][: self.column]
            row[1] = False
            del self.rows[self.row + 1:]
        elif name == "K":
            self.rows[self.row] = [[], False]
        elif name == "n":
            self.requests += 1
            return "\x1b[%d;%dR" % (self.row - self.top + 1, self.column + 1)
        elif name == "h":
            self.frames += 1
        elif name not in "ml":
            raise SystemExit("menu-terminal: unknown sequence %r %r" % (value, name))
        return ""

    def resize(self, width, height):
        lines, line = [], []
        first = last = self.row
        while first and self.rows[first - 1][1]:
            first -= 1
        while self.rows[last][1] and last + 1 < len(self.rows):
            last += 1
        cursor_rows, cursor_at, cursor_column = self.rows[first:last + 1], self.row - first, self.column
        offset = place = None
        for number, (row, wrapped) in enumerate(self.rows):
            if number == self.row:
                place = len(lines)
                offset = len(line) + self.column + (1 if self.waiting else 0)
            line = line + row + ([" "] * (self.width - len(row)) if wrapped else [])
            if not wrapped:
                lines.append(line)
                line = []
        if line:
            lines.append(line)
        self.rows = []
        for number, line in enumerate(lines):
            while line and line[-1] == " ":
                line = line[:-1]
            pieces, piece = [], []
            for cell in line:
                if cell == "" or len(piece) + cells(cell[0]) <= width:
                    piece.append(cell)
                else:
                    pieces.append(piece)
                    piece = [cell]
            pieces.append(piece)
            if number == place:
                self.row = len(self.rows) + min(offset // width, len(pieces))
                self.column = offset % width
                if offset // width >= len(pieces):
                    pieces.append([])
                if self.keep_cursor_line:
                    # The rows as they were, cut at the new width
                    pieces = [row[:width] for row, _ in cursor_rows]
                    self.row = len(self.rows) + cursor_at
                    self.column = min(cursor_column, width - 1)
            self.rows.extend([piece, at < len(pieces) - 1] for at, piece in enumerate(pieces))
        self.width, self.height = width, height
        self.waiting = False
        self.top = max(0, len(self.rows) - height)
        self.top = min(self.top, self.row)

    def lines(self):
        """The logical lines: a wrapped one is one line, whatever the width."""
        result, line = [], ""
        for row, wrapped in self.rows:
            line += "".join(row)
            if not wrapped:
                result.append(line.rstrip())
                line = ""
        if line:
            result.append(line.rstrip())
        while result and not result[-1]:
            result.pop()
        return result

    def view(self):
        return ["".join(row).rstrip() for row, _ in self.rows[self.top:self.top + self.height]]


class Terminal:
    def __init__(self, width, height, command, mute=False, late=False):
        self.screen = Screen(width, height)
        self.mute = mute
        self.late, self.held, self.due = late, "", 0
        self.status = None
        self.output = tempfile.NamedTemporaryFile(delete=False)
        self.undecoded = b""
        self.master, slave = pty.openpty()
        self.set_size(width, height)
        self.before = termios.tcgetattr(slave)
        self.slave = slave
        environment = dict(os.environ, TERM="xterm-256color")
        self.report, report = os.pipe()
        release, self.release = os.pipe()
        self.process = os.fork()
        if self.process == 0:
            os.close(self.release)
            self.lead(slave, command, environment, report, release)
        os.close(report)
        os.close(release)
        # A blocked system call would hold up the whole run: stops, and says where it stood.
        faulthandler.dump_traceback_later(60, exit=True)

    def lead(self, slave, command, environment, report, release):
        """The process the terminal belongs to: runs the script, reports its status and stays until it is
        released, since macOS takes the terminal away from everyone when this process ends."""
        try:
            os.setsid()
            fcntl.ioctl(slave, termios.TIOCSCTTY, 0)
            script = os.fork()
            if script == 0:
                # A suite that runs in the background ignores both, and bash cannot trap what it
                # was started with as ignored.
                signal.signal(signal.SIGINT, signal.SIG_DFL)
                signal.signal(signal.SIGQUIT, signal.SIG_DFL)
                os.dup2(slave, 0)
                os.dup2(self.output.fileno(), 1)
                os.dup2(slave, 2)
                os.closerange(3, 256)
                os.execvpe(command[0], command, environment)
            signal.signal(signal.SIGINT, signal.SIG_IGN)
            for name in (signal.SIGQUIT, signal.SIGTERM, signal.SIGHUP):
                signal.signal(name, signal.SIG_IGN)
            ended = 0
            while not ended:
                ended, status = os.waitpid(script, os.WNOHANG)
                # Readable without a word means that the other side is gone: nothing may outlive it.
                if not ended and select.select([release], [], [], 0.01)[0]:
                    os.killpg(0, signal.SIGKILL)
            status = -os.WTERMSIG(status) if os.WIFSIGNALED(status) else os.WEXITSTATUS(status)
            os.write(report, str(status).encode())
            os.read(release, 1)
        finally:
            os._exit(1)

    def set_size(self, width, height):
        fcntl.ioctl(self.master, termios.TIOCSWINSZ, struct.pack("HHHH", height, width, 0, 0))

    def pump(self, seconds):
        """Takes in what comes within SECONDS; returns whether anything did."""
        if self.held and time.monotonic() > self.due:
            os.write(self.master, self.held.encode())
            self.held = ""
        if not select.select([self.master], [], [], seconds)[0]:
            return False
        try:
            data = os.read(self.master, 65536)
        except OSError:
            return False
        if not data:
            return False
        data = self.undecoded + data
        for cut in range(4):
            try:
                text = data[: len(data) - cut].decode()
                break
            except UnicodeDecodeError:
                continue
        else:
            text, cut = data.decode(errors="replace"), 0
        self.undecoded = data[len(data) - cut:] if cut else b""
        answer = self.screen.feed(text)
        if answer and self.late:
            self.held, self.due = answer, time.monotonic() + 1.1
        elif answer and not self.mute:
            os.write(self.master, answer.encode())
        return True

    def ended(self):
        if self.status is None:
            if select.select([self.report], [], [], 0)[0]:
                self.status = int(os.read(self.report, 16) or b"1")
                while self.pump(0.05):
                    pass
        return self.status is not None

    def wait_frame(self, frames, limit=LIMIT):
        end = time.monotonic() + limit
        while self.screen.frames < frames and not self.ended():
            if time.monotonic() > end:
                self.finish()
                raise SystemExit("menu-terminal: no answer within %d s\n%s" % (limit, "\n".join(self.screen.view())))
            self.pump(0.02)

    def send(self, text):
        if not self.ended():
            os.write(self.master, text.encode())

    def step(self, name, value=""):
        frames = self.screen.frames + 1
        if name == "key":
            text = "".join("\x1b" + key[4:] if key.startswith("alt-") else KEYS[key] for key in value.split(","))
            self.send(text)
        elif name == "type":
            self.send(value)
        elif name == "split":
            for byte in value:
                self.send(byte)
                time.sleep(0.005)
        elif name == "size":
            width, height = map(int, value.split("x"))
            if (width, height) == (self.screen.width, self.screen.height):
                return
            self.screen.resize(width, height)
            self.set_size(width, height)
        elif name == "signal":
            os.killpg(self.process, getattr(signal, "SIG" + value))
        else:
            raise SystemExit("menu-terminal: unknown step %r" % name)
        self.wait_frame(frames)

    def finish(self):
        """Ends the script if it still runs. Returns its status and the lines of its stdout."""
        end = time.monotonic() + 2
        while not self.ended() and time.monotonic() < end:
            self.pump(0.02)
        if not self.ended():
            self.status = "running"
        # A script that was killed can end before its child has put the terminal back.
        end = time.monotonic() + 1
        while True:
            self.changes = changes(self.before, termios.tcgetattr(self.slave))
            if not self.changes or time.monotonic() > end:
                break
            self.pump(0.02)
        os.killpg(self.process, signal.SIGKILL)
        while not os.waitpid(self.process, os.WNOHANG)[0]:
            self.pump(0.02)
        os.close(self.report)
        os.close(self.release)
        os.close(self.slave)
        os.close(self.master)
        self.output.close()
        with open(self.output.name, encoding="utf-8") as file:
            text = file.read()
        os.unlink(self.output.name)
        return self.status, text.splitlines()


def main(arguments):
    size, arguments = arguments[0], arguments[1:]
    end = arguments.index("--")
    steps, command = arguments[:end], arguments[end + 1:]
    mute = steps[:1] == ["mute"]
    keep = steps[:1] == ["keep-cursor-line"]
    late = steps[:1] == ["late"]
    typed = mute or late or steps[:1] == ["typed"]
    if typed or keep:
        steps = steps[1:]
    width, height = map(int, size.split("x"))
    terminal = Terminal(width, height, [os.environ.get("BASH", "bash"), "-c", command[0], "menu", *command[1:]], mute, late)
    terminal.screen.keep_cursor_line = keep
    if typed:
        end = time.monotonic() + LIMIT
        while time.monotonic() < end:
            if not terminal.held and any("ready" in line or line.endswith(":") for line in terminal.screen.lines()):
                break
            terminal.pump(0.02)
    else:
        terminal.wait_frame(1)
    for step in steps:
        name, _, value = step.partition(" ")
        if name == "show":
            for line in terminal.screen.view():
                print("show " + line)
            suspend = termios.tcgetattr(terminal.slave)[6][termios.VSUSP]
            print("suspend " + ("on" if suspend == b"\x1a" else "off"))
        elif typed:
            terminal.send(KEYS["enter"] if value == "enter" else value)
        else:
            terminal.step(name, value)
    status, output = terminal.finish()
    print("status %s" % status)
    print("requests %d" % terminal.screen.requests)
    print("terminal " + ("changed: " + ", ".join(terminal.changes) if terminal.changes else "restored"))
    for line in output:
        print("out " + line)
    for line in terminal.screen.lines():
        print("screen " + line)


if __name__ == "__main__":
    main(sys.argv[1:])
