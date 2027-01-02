#!/usr/bin/env python3
"""Let only a few Java/Rust compilers run at once; pause the rest (SIGSTOP).

ninja runs with ~80 jobs for the distcc workers, but javac/turbine/rustc always run
on the main 16 GB runner. Dozens at once swap until the build crawls or the runner dies.
Usage: java-limit.py <source-dir> [limit]   (SIGTERM resumes everything and exits)
"""
import os, signal, sys, time

NAMES = {"java", "javac", "rustc", "clippy-driver"}
src = os.path.realpath(sys.argv[1])
limit = int(sys.argv[2]) if len(sys.argv) > 2 else 4
paused, done = set(), False


def send(pid, sig):
    try:
        os.kill(pid, sig)
    except (ProcessLookupError, PermissionError):
        pass


def processes():
    table = {}
    for entry in os.listdir("/proc"):
        if not entry.isdigit():
            continue
        try:
            with open(f"/proc/{entry}/stat") as f:
                stat = f.read()
        except OSError:
            continue
        name = stat[stat.index("(") + 1 : stat.rindex(")")]
        rest = stat[stat.rindex(")") + 2 :].split()
        table[int(entry)] = (name, int(rest[1]), int(rest[19]), rest[0])
    return table


def inside_build(pid):
    try:
        cwd = os.readlink(f"/proc/{pid}/cwd")
    except OSError:
        return False
    return cwd == src or cwd.startswith(src + "/")


def stop(*_):
    global done
    done = True


signal.signal(signal.SIGTERM, stop)
signal.signal(signal.SIGINT, stop)
while not done:
    table = processes()
    mine = {p for p, v in table.items() if v[0] in NAMES and v[3] != "Z" and inside_build(p)}

    def child_of_compiler(pid):  # its parent may be waiting for it: never pause it
        pid = table[pid][1]
        while pid in table and pid > 1:
            if pid in mine:
                return True
            pid = table[pid][1]
        return False

    top = sorted((p for p in mine if not child_of_compiler(p)), key=lambda p: (table[p][2], p))
    hold = set(top[limit:])  # the oldest keep running, so there is always progress
    for pid in hold - paused:
        send(pid, signal.SIGSTOP)
    for pid in paused - hold:
        send(pid, signal.SIGCONT)
    paused = hold
    time.sleep(0.3)
for pid in paused:
    send(pid, signal.SIGCONT)
