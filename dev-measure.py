#!/usr/bin/env python3
"""Workspace: what a running terminal app costs while it sits there.

    dev measure bench|dev|ghostty [seconds]   sample the app, print a table row
    dev tick                                  a stand-in agent for the measured scene

`measure` reads the kernel's own counters for the app's process and for the web content
processes it is responsible for: CPU time, wakeups and memory footprint. Shells and the
programs in them are left out; they are the load, the same in every app measured.

`tick` runs a script named `claude` that redraws a status line once a second, as a working
agent does. The workspace scan takes it for an agent, so the scene needs no real one.
"""

import ctypes
import os
import sys
import time

libc = ctypes.CDLL(None, use_errno=True)

APPS = {
    "bench": "/Applications/Bench.app/Contents/MacOS/ghostty",
    "dev": os.path.join(os.path.dirname(os.path.abspath(__file__)), "zig-out/Ghostty.app/Contents/MacOS/ghostty"),
    "ghostty": "/Applications/Ghostty.app/Contents/MacOS/ghostty",
}

# Fields of `rusage_info_v4` after its 16-byte UUID, as indexes into 64-bit words.
USER_TIME, SYSTEM_TIME, IDLE_WAKEUPS, INTERRUPT_WAKEUPS = 0, 1, 2, 3
FOOTPRINT = 7
RUSAGE_INFO_V4 = 4
RUSAGE_WORDS = 48


class Timebase(ctypes.Structure):
    _fields_ = [("numer", ctypes.c_uint32), ("denom", ctypes.c_uint32)]


def ticks_to_seconds():
    """CPU times come in machine ticks; this is one tick in seconds."""
    info = Timebase()
    libc.mach_timebase_info(ctypes.byref(info))
    return info.numer / info.denom / 1e9


def all_pids():
    count = libc.proc_listallpids(None, 0)
    pids = (ctypes.c_int * (count + 64))()
    count = libc.proc_listallpids(pids, ctypes.sizeof(pids))
    return [pid for pid in pids[:count] if pid > 0]


def path_of(pid):
    buffer = ctypes.create_string_buffer(4096)
    length = libc.proc_pidpath(pid, buffer, len(buffer))
    return buffer.value.decode("utf-8", "replace") if length > 0 else ""


def responsible_for(pid):
    """The app a helper process works for; web content processes are not its children."""
    try:
        return libc.responsibility_get_pid_responsible_for_pid(pid)
    except AttributeError:
        return -1


def usage(pid):
    """(cpu ticks, wakeups, footprint bytes), or None when the process is gone."""
    buffer = (ctypes.c_uint64 * (2 + RUSAGE_WORDS))()
    if libc.proc_pid_rusage(pid, RUSAGE_INFO_V4, ctypes.byref(buffer)) != 0:
        return None
    words = buffer[2:]
    return (
        words[USER_TIME] + words[SYSTEM_TIME],
        words[IDLE_WAKEUPS] + words[INTERRUPT_WAKEUPS],
        words[FOOTPRINT],
    )


def find(binary):
    """The app's process and the web processes it is responsible for."""
    pids = all_pids()
    app = next((pid for pid in pids if path_of(pid) == binary), None)
    if app is None:
        return None, []
    web = [pid for pid in pids if pid != app and responsible_for(pid) == app and "WebKit" in path_of(pid)]
    return app, web


def total(pids):
    cpu = wakeups = footprint = 0
    for pid in pids:
        sample = usage(pid)
        if sample is None:
            continue
        cpu += sample[0]
        wakeups += sample[1]
        footprint += sample[2]
    return cpu, wakeups, footprint


def spread(first, second):
    """How far two halves of a run sit from each other, as a share of their mean."""
    mean = (first + second) / 2
    return abs(first - second) / mean if mean > 0 else 0.0


def measure(name, seconds):
    binary = APPS.get(name)
    if binary is None:
        sys.exit("usage: dev measure bench|dev|ghostty [seconds]")
    app, web = find(binary)
    if app is None:
        sys.exit(f"{name} is not running ({binary})")

    tick = ticks_to_seconds()
    groups = {"app": [app], "web": web}
    print(f"Sampling {name} (pid {app}, {len(web)} web processes) for {seconds}s. Leave it alone.", file=sys.stderr)

    # Three readings: start, middle, end. The two halves show how steady the scene is.
    readings = []
    for index in range(3):
        if index:
            time.sleep(seconds / 2)
        readings.append((time.monotonic(), {key: total(pids) for key, pids in groups.items()}))

    def rates(start, end, key):
        elapsed = end[0] - start[0]
        cpu = (end[1][key][0] - start[1][key][0]) * tick / elapsed * 100
        wakeups = (end[1][key][1] - start[1][key][1]) / elapsed
        return cpu, wakeups

    row = [name]
    steady = True
    for key in ("app", "web"):
        cpu, wakeups = rates(readings[0], readings[2], key)
        footprint = readings[2][1][key][2] / 1e6
        row += [f"{cpu:.1f}%", f"{wakeups:.0f}/s", f"{footprint:.0f} MB"]
        halves = [rates(readings[i], readings[i + 1], key)[0] for i in (0, 1)]
        # Below half a percent of a core the halves differ by noise alone.
        if max(halves) > 0.5 and spread(*halves) > 0.10:
            steady = False
            print(f"{key}: CPU moved between halves ({halves[0]:.1f}% then {halves[1]:.1f}%)", file=sys.stderr)

    print("| app | CPU | wakeups | memory | web CPU | web wakeups | web memory |")
    print("|---|---|---|---|---|---|---|")
    print("| " + " | ".join(row) + " |")
    if not steady:
        print("The two halves differ by more than 10%; run it again on a settled scene.", file=sys.stderr)
        sys.exit(1)


TICKER = """#!/bin/sh
# A stand-in for a working agent: one status line, redrawn every second.
start=$(date +%s)
frames='|/-\\'
i=0
printf 'Stand-in agent. Control-C ends it; end it before quitting the app.\\n'
while :; do
  i=$(( (i + 1) % 4 ))
  frame=$(printf '%s' "$frames" | cut -c$((i + 1)))
  printf '\\r%s Working… %ss · esc to interrupt ' "$frame" "$(( $(date +%s) - start ))"
  sleep 1
done
"""


def tick():
    folder = os.path.join(os.environ.get("TMPDIR", "/tmp"), "bench-tick")
    os.makedirs(folder, exist_ok=True)
    script = os.path.join(folder, "claude")
    with open(script, "w") as handle:
        handle.write(TICKER)
    os.execv("/bin/sh", ["sh", script])


if __name__ == "__main__":
    command = sys.argv[1] if len(sys.argv) > 1 else ""
    if command == "tick":
        tick()
    elif command == "measure" and len(sys.argv) > 2:
        measure(sys.argv[2], float(sys.argv[3]) if len(sys.argv) > 3 else 60)
    else:
        sys.exit("usage: dev measure bench|dev|ghostty [seconds] | dev tick")
