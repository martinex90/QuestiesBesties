# Names nothing uses: S.* functions and file-level locals that appear only once, and pictures no file names.
#     python3 qa/unused.py          all of them
#     python3 qa/unused.py main     only those that weren't there yet in that commit or branch
# A name here can still be meant for a macro or a later use, so look before you delete it.
import glob, os, re, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.chdir(ROOT)


def code(text): return re.sub(r"--[^\n]*", "", text)


def unused(files):
    everything = "\n".join(files.values())
    lua = "\n".join(code(t) for f, t in files.items() if f.endswith(".lua"))
    found = {"S." + n for n in set(re.findall(r"function S\.(\w+)|^S\.(\w+) =", lua, re.M)) for n in n if n and len(re.findall(rf"\bS\.{n}\b", lua)) == 1}

    for f, t in files.items():
        if not f.endswith(".lua"): continue

        t = code(t)
        names = set(re.findall(r"^local function (\w+)", t, re.M)) | {n for l in re.findall(r"^local ([\w, ]+?)(?: =|$)", t, re.M) for n in re.split(r",\s*", l) if re.fullmatch(r"\w+", n)}
        found |= {f"{f}: {n}" for n in names if len(re.findall(rf"\b{n}\b", t)) == 1}

    for f in glob.glob("QuestiesBesties/Media/*"):
        if os.path.splitext(os.path.basename(f))[0] not in everything: found.add(f.replace("\\", "/"))

    return found


now = {os.path.basename(f): open(f, encoding="utf-8").read() for e in ("lua", "xml", "toc") for f in glob.glob("QuestiesBesties/*." + e)}
found = unused(now)

if len(sys.argv) > 1:
    show = lambda *a: subprocess.run(["git", *a], capture_output=True, text=True, encoding="utf-8", check=True).stdout
    names = [n for n in show("ls-tree", "--name-only", sys.argv[1], "QuestiesBesties/").split("\n") if n.endswith((".lua", ".xml", ".toc"))]
    found -= unused({os.path.basename(n): show("show", sys.argv[1] + ":" + n) for n in names})

print("\n".join(sorted(found)) or "nothing")
