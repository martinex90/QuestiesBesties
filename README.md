<img src="docs/logo.png" alt="Two happy exclamation marks side by side" width="96" align="right">

# QuestiesBesties

Quest with your friends on WoW Forever, and always know who has done what.

- **Sync quest logs** with up to 10 friends, by itself whenever you're both online. Tooltips, quest givers and your quest log show who has a quest, who is ready to turn it in and who has done it.
- **Catch up**: pick a friend and get the quests they did that you haven't, zone by zone in the best order. For one zone, use our tab on the game's map.
- **Follow the path** step by step, with an arrow on the next stop and every stop on a map, also as a tab in the game's own map.

## Install

1. In [WowUp](https://wowup.io), choose Get Addons > **Install from URL** and paste `https://github.com/martinex90/QuestiesBesties`.
2. Exit WoW completely and start it again.

Or unzip the file from [Releases](https://github.com/martinex90/QuestiesBesties/releases) into `_forever_\Interface\AddOns`.

**Coming from Sterling Quest Sync?** Only one of the two should be on. QuestiesBesties asks at login and turns the other one off for you. It starts with an empty partner list, so add your friends again.

## First steps

1. **Sync** tab > **+ Add**: pick someone from the list (it finds friends, Battle.net friends, guildmates and your group), or type a character name. They get a prompt to accept.
2. **Catch-up** tab: pick the friend, then **Start path**.
3. The **Path** tab takes you from there.

`/qb` opens the window, and `/qb help` explains the rest. The minimap button works too.

## Works with

All three are optional.

- **Questie**: needed for the Catch-up tab, and for status on quest givers and map pins.
- **TomTom**: the arrow to your next step. Without it you get the game's own map pin.
- **[Shortest Path Forever](https://github.com/cjber/shortest-path-forever)**: shows the way when your next step is in another zone. Turn off its "Follow TomTom's arrow" setting.

Friends who use [Sterling Quest Sync](https://github.com/SterlingAddons/SterlingQuest) can sync with you as well.

## Something wrong?

Open an [issue](https://github.com/martinex90/QuestiesBesties/issues) and paste what the chat said.

## Credits

Based on [Sterling Quest Sync](https://github.com/SterlingAddons/SterlingQuest) by Sterling. Bundles ChatThrottleLib (Mikk), LibDeflate (Haoqian He) and LibStub.

[MIT license](LICENSE). Made by martinex90, 🤖 with a little help from Claude.
