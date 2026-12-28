# Runs every test, several side by side:
#     python3 qa/run.py                 all of it (10 to 15 seconds); the last line is SUITE OK or SUITE HAS FAILURES
#     python3 qa/run.py t_sync layout   only the parts whose names start with these
#     python3 qa/run.py -j 4            at most 4 at a time
# Every qa/t_*.py is picked up by itself. Needs Python 3 with lupa and Pillow (pip install lupa Pillow).
import os, re, subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor

QA = os.path.dirname(os.path.abspath(__file__))
OLD = os.path.join(QA, "old-scenarios")
OLD_FILES = "smoke order cupath cu disco stranger stranger2 rebuild appear place npc sect me me2".split()
SLOW = ("t_catchupall", "t_multi", "t_catchuppath", "layout", "t_smoke", "old/smoke", "t_style", "t_sync")   # started first


# Runs one Python file and returns what it printed.
def python(args, cwd=QA, **env):
    env = dict(os.environ, PYTHONIOENCODING="utf-8", PYTHONDONTWRITEBYTECODE="1", **env)

    try:
        r = subprocess.run([sys.executable] + args, cwd=cwd, env=env, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=600)
    except subprocess.TimeoutExpired:
        return "stopped after 10 minutes"

    return (r.stdout + r.stderr).strip()


# Each of these returns: is it fine, what to show about it, and the lines that say what's wrong.
def test(name):
    lines = python([name + ".py"]).split("\n")
    passed, failed = (sum(l.startswith(w) for l in lines) for w in ("PASS", "FAIL"))

    return failed == 0 and lines[-1] == "ALL OK", f"{passed} passed, {failed} failed  [{lines[-1][:100]}]", [l for l in lines if not l.startswith("PASS")]


def layout(args, **env):
    lines = python(["t_layout.py", "-q"] + args, **env).split("\n")
    found = [l for l in lines[1:] if re.search("OVERLAP|OUTSIDE|CUT OFF|AMBIGUOUS", l)]
    fine = re.match(r"errors: 0 .*\[\]$", lines[-1]) is not None

    return not found and fine, f"{len(found)} findings  [{lines[-1][:100]}]", found or lines[-12:]


def scenario(name):
    lines = [l for l in python([os.path.join(QA, "old.py"), name + ".lua"], cwd=OLD).split("\n") if not l.startswith("CHAT")]
    bad = [l for l in lines if re.search(r"fail\b|traceback|attempt to|snag|ERR ", l, re.I) and not re.search(r"snags:\s*0", l)]
    errors = [l for l in lines if l.startswith("ERRORS:")]

    return not bad and errors[-1:] == ["ERRORS: 0"], errors[-1] if errors else "didn't finish", bad or lines[-12:]


def lint():
    lines = python(["lint.py"]).split("\n")

    return lines[-1] == "lint findings: 0", lines[-1], lines


parts = {f[:-3]: (test, f[:-3]) for f in sorted(os.listdir(QA)) if re.match(r"t_\w+\.py$", f) and f != "t_layout.py"}
jobs = {k: (lambda f=f, a=a: f(a)) for k, (f, a) in parts.items()}
jobs.update({"old/" + f: (lambda f=f: scenario(f)) for f in OLD_FILES})
jobs.update({"layout font x1": lambda: layout([], FONT_SCALE="1"), "layout font x1.25": lambda: layout([], FONT_SCALE="1.25"), "layout colour-blind": lambda: layout(["cb"]), "lint": lint})

args = sys.argv[1:]
workers = max(2, min(10, (os.cpu_count() or 4) - 2))

if "-j" in args:
    i = args.index("-j")
    workers = int(args[i + 1])
    del args[i:i + 2]

names = [k for k in jobs if not args or k.startswith(tuple(args))]

if not names: sys.exit("No part's name starts with " + " or ".join(args) + ".")

start = time.time()

with ThreadPoolExecutor(workers) as pool:
    waiting = {k: pool.submit(jobs[k]) for k in sorted(names, key=lambda k: not k.startswith(SLOW))}
    done = {k: waiting[k].result() for k in names}

for k, (fine, says, wrong) in done.items():
    print(f"{'ok  ' if fine else 'FAIL'} {k}: {says}")

    if not fine: print("\n".join("       " + l[:300] for l in wrong[:12]))

bad = [k for k in names if not done[k][0]]
print(f"{len(names)} parts, {time.time() - start:.0f} s")
print("SUITE HAS FAILURES: " + ", ".join(bad) if bad else "SUITE OK")
sys.exit(1 if bad else 0)
