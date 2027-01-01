<img src="docs/logo.png" alt="Two happy exclamation marks side by side" width="96" align="right">

# QuestiesBesties

Quest with your friends on WoW Forever, and always know who has done what.

- **Sync quest logs** with up to 10 friends, by itself whenever you're both online. Tooltips, quest givers and your quest log show who has a quest, who is ready to turn it in and who has done it.
- **Catch up**: get the quests your friends did that you haven't, zone by zone in the best order. For one zone, use our tab on the game's map.
- **Follow the path** step by step, with an arrow on the next stop and every stop on a map, also as a tab in the game's own map.

## Install

1. In [WowUp](https://wowup.io), choose Get Addons > **Install from URL** and paste `https://github.com/martinex90/QuestiesBesties`.
2. Exit WoW completely and start it again.

Or unzip the file from [Releases](https://github.com/martinex90/QuestiesBesties/releases) into `_forever_\Interface\AddOns`.

**Coming from Sterling Quest Sync?** The two don't sync with each other, so your friends need QuestiesBesties too. It starts with an empty partner list: add them again. You can leave the other one on, but you don't need both.

## First steps

1. **Sync** tab > **+ Add**: pick someone from the list (it finds friends, Battle.net friends, guildmates and your group), or type a character name. They get a prompt to accept.
2. **Catch-up** tab: **Start path for all zones**, or the button in front of one zone or quest. It counts every friend who's ticked on the Sync tab. **Show my completed quests** adds what your friends still need. Right-click a quest to hide it. Low-level quests and ones you can't take are left out unless you turn that off in Options > Sync.
3. The **Path** tab takes you from there.

Rarely online together? At a mailbox, **Send sync** mails your friends what they're missing, and what they sent you is read by itself. Options > Sync can send by itself too. You need to have synced live once.

`/qb` opens the window, and `/qb help` explains the rest. The minimap button works too.

## Works with

All three are optional.

- **Questie**: needed for the Catch-up tab, and for status on quest givers and map pins.
- **TomTom**: the arrow to your next step. Without it you get the game's own map pin.
- **[Shortest Path Forever](https://github.com/cjber/shortest-path-forever)**: shows the way when your next step is in another zone. Turn off its "Follow TomTom's arrow" setting.

## Something wrong?

Open an [issue](https://github.com/martinex90/QuestiesBesties/issues) and paste what the chat said.

## Credits

Based on [Sterling Quest Sync](https://github.com/SterlingAddons/SterlingQuest) by Sterling. Bundles ChatThrottleLib (Mikk), LibDeflate (Haoqian He) and LibStub.

[MIT license](LICENSE). Made by martinex90, 🤖 with a little help from Claude.
