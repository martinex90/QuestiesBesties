# Versions: internal builds add a fourth part (1.0.0.01, .02 ...), releases drop it and bump another one. Internal builds sort after the
# release they started from and before the next one.
import os
import re
import sim

QA = os.path.dirname(os.path.abspath(__file__))
ok = True


def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))

    if not cond:
        ok = False


A = sim.Player("Kaelith Emberfall")
B = A.S.BuildOf
toc = open(os.path.join(sim.SRC, "QuestiesBesties.toc"), encoding="utf-8").read()
ver = re.search(r"## Version: (\S+)", toc).group(1)
build = int(re.search(r"## X-Build: (\d+)", toc).group(1))

check("toc X-Build matches the version (%s = %d)" % (ver, build), B(ver) == build and A.S.BUILD == build)
check("internal builds sort between releases: 1.3.17 < 1.3.17.01 < 1.3.17.14 < 1.3.18",
      B("1.3.17") < B("1.3.17.01") < B("1.3.17.14") < B("1.3.18") < B("1.3.18.01") < B("1.3.19"))
check("  1.3.17 = 10317000, 1.3.17.03 = 10317003, 1.3.18 = 10318000", (B("1.3.17"), B("1.3.17.03"), B("1.3.18")) == (10317000, 10317003, 10318000))
check("  a leading zero doesn't matter (1.3.17.03 = 1.3.17.3)", B("1.3.17.03") == B("1.3.17.3"))
check("  three-digit internal parts if ever needed (1.3.17.99 < 1.3.17.100 < 1.3.18)", B("1.3.17.99") < B("1.3.17.100") < B("1.3.18"))
check("CompareVer: an internal build is newer than its release, older than the next",
      A.S.CompareVer("1.3.17.02", "1.3.17") == 1 and A.S.CompareVer("1.3.17.02", "1.3.18") == -1 and A.S.CompareVer("1.3.17.02", "1.3.17.2") == 0)

# A partner's version, as their AVER message would leave it, against this copy
me = A.S.ADDON_VER = "1.2.0.01"
A.S.AddPartner("Brannoc Ashvale", True)


def state(theirs):
    A.S.FindPartner("Brannoc Ashvale")[0].ver = theirs
    return A.S.VersionState("Brannoc Ashvale")[0]


check("partner on an older release shows as older", state("1.1.9") == "older")
check("partner on a later release shows as newer", state("1.3.0") == "newer")
check("partner on the same internal build is the same", state(me) == "same")
check("partner last seen on a version from before our own sync can't sync", state("1.0.0") == "nosync" and state("0.3.22") == "nosync" and state("1.1.0") == "older")

check("no Lua errors", A.errors() == 0, A.errors())
print("ALL OK" if ok else "SOME FAILED")
