# QuestiesBesties: notes for Claude

A World of Warcraft: Forever add-on (Lua 5.1) that keeps friends' quest logs in step. README.md says what it does, for players. [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) says how it works: read it down to "Data that can be mined" before the first change, and search the rest for the function or the window you're changing.

This repo is public, and so is this file. Nothing about the owner, their friends, their machines or other projects goes in here, in commits, in release notes or in pictures. Examples and tests use the made-up names (Kaelith Emberfall, Brannoc Ashvale).

## Commands

| | |
|---|---|
| `python3 qa/run.py` | every test, side by side; must end in `SUITE OK` before a commit |
| `python3 qa/run.py t_sync layout` | only the parts that start with these names |
| `python3 qa/style.py QuestiesBesties/*.lua` | puts the code in the house style; run it after every Lua change, also on `qa/*.lua` |
| `python3 qa/against_sterling.py <folder>` | syncs with a real copy of Sterling Quest Sync; run it when sync code changes |
| `python3 qa/shots.py` | rough pictures of the windows, in `qa/shots/` |
| `python3 qa/unused.py main` | what your change left unused |
| `python3 tools/icons.py` | draws the icons and the logo; `CHOSEN` picks which one |
| `python3 tools/release.py` | tests, then the zip and `release.json` in `dist/`; publishes nothing |

Setup: Python 3 with `pip install lupa Pillow`. `qa/bytecode.sh` also needs `luac5.1` (Debian/Ubuntu: `lua5.1`).

## Rules

- **It keeps syncing with Sterling Quest Sync.** The message prefix, the protocol number, the message tags and the pasted strings stay as they are ("What must stay the same" in DEVELOPMENT.md). When a change seems to need one of them, ask the owner first.
- **Saved data keeps its names**, `QuestiesBestiesDB` and `QuestiesBestiesAccountDB`, and stays readable for the next version: players lose their partners otherwise.
- **No copied code or data** from Questie or Shortest Path Forever (GPL), or Leatrix Maps (all rights reserved). Reading them to see how the game or their public functions behave is fine. Sterling's copyright line stays in LICENSE, and the credit in the README, the toc and Help > Credits.
- **Prefer what the game or Questie already knows** over a table of our own: a table has to be kept up to date by hand.
- **Every change comes with a test** in `qa/t_*.py` (picked up by itself), and one that fails without the change.
- **Texts in the windows are short and plain**, without hint lines under every control. A setting has to earn its place: when one answer suits everybody, it isn't a setting.
- **One commit per change**, so each can be undone with `git revert`. The message says what a player notices, and why.
- The tests can't see missing textures, layering or real font widths, and they stand in for the game's own rules. Say "not tried in the game" until somebody has.

## A release

Only when the owner says so: each one reaches every player through WowUp.

1. Raise `## Version` and `## X-Build` in `QuestiesBesties/QuestiesBesties.toc` (1.2.3 is 10203000; `tools/release.py` checks it). Commit.
2. `python3 tools/release.py`.
3. Write the notes: what's new for a player, what changed, how to install. When a file was added or removed, say that WoW must be closed completely and started again; otherwise `/reload` is enough.
4. Push, then `gh release create v1.2.3 dist/QuestiesBesties-1.2.3.zip dist/release.json --title "QuestiesBesties 1.2.3" --notes-file <file>`.
5. Download both files from the release page without signing in, and compare them with `dist/`.

A normal release, never a pre-release: WowUp hides those from most people. `release.json` has to be there, or WowUp can't tell that it fits the game.
