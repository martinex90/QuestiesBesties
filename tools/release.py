# Builds dist/QuestiesBesties-<version>.zip and dist/release.json (WowUp reads that one) from the last commit, after running the tests.
#     python3 tools/release.py
# It publishes nothing. CLAUDE.md says how a release goes out.
import io, json, os, re, subprocess, sys, tarfile, zipfile

NAME = "QuestiesBesties"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FLAVORS = {"16": "forever", "11": "classic", "20": "bcc"}   # what WowUp calls the game, by the start of the toc's interface number
os.chdir(ROOT)


def git(*args):
    return subprocess.run(["git", *args], capture_output=True, check=True).stdout


if git("status", "--porcelain").strip(): sys.exit("Commit first: the zip is made from the last commit.")

tar = tarfile.open(fileobj=io.BytesIO(git("archive", "HEAD", NAME, "LICENSE")))
files = {m.name: tar.extractfile(m).read() for m in tar.getmembers() if m.isfile()}
files = {path: data.replace(b"\r\n", b"\n") if path.endswith((".lua", ".toc", ".xml", "LICENSE")) else data for path, data in files.items()}
files[NAME + "/LICENSE.txt"] = files.pop("LICENSE")
toc = files[f"{NAME}/{NAME}.toc"].decode()
version, build, interface = (re.search(r"^## " + key + r": (.+)$", toc, re.M).group(1).strip() for key in ("Version", "X-Build", "Interface"))

# X-Build is the version as a number: 1.2.3 is 10203000, 1.2.3.04 is 10203004
major, minor, patch, inner = (int(n) for n in (version.split(".") + ["0"])[:4])
right = major * 10000000 + minor * 100000 + patch * 1000 + inner

if int(build) != right: sys.exit(f"The toc's X-Build is {build}, but version {version} needs {right}.")

run = subprocess.run([sys.executable, "qa/run.py"], capture_output=True, text=True, encoding="utf-8")

if run.returncode: sys.exit("The tests fail:\n" + run.stdout[-2000:])

os.makedirs("dist", exist_ok=True)
name = f"{NAME}-{version}.zip"

with zipfile.ZipFile("dist/" + name, "w", zipfile.ZIP_DEFLATED) as z:
    for path in sorted(files): z.writestr(zipfile.ZipInfo(path, (2026, 1, 1, 0, 0, 0)), files[path], zipfile.ZIP_DEFLATED)

flavors = [{"flavor": FLAVORS[n.strip()[:2]], "interface": int(n)} for n in interface.split(",")]

with open("dist/release.json", "w", newline="\n") as f:
    json.dump({"releases": [{"name": NAME, "version": version, "filename": name, "nolib": False, "metadata": flavors}]}, f, indent=2)

check = subprocess.run([sys.executable, "qa/zipcheck.py", "dist/" + name], capture_output=True, text=True)
print(check.stdout.strip())

if "ZIP OK" not in check.stdout: sys.exit(1)

print(f"dist/{name} and dist/release.json", ", ".join(f"{f['flavor']} {f['interface']}" for f in flavors))
