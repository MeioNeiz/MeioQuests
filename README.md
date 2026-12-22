# Meio Quests

Where's the next quest mob, and how far? One tracker shows every quest by zone with the yards to it, a button for its item, and pins on the map.

For WoW Forever. Each part has its own switch.

![The quest tracker in Duskwood: quests under their zone headings with their level, the yards to each quest's next spot, a button beside the quests with an item to use, a quest to hand in with the NPC's name, and a star on a quest new on Forever](docs/tracker.png)

## What it does

Replaces Blizzard's quest tracker. Needs Questie (or QuestieDB) for the yards, map pins and quest givers; keep Questie and turn off its own tracker. `/meioquests tracker off` brings Blizzard's back.

- Quests by zone, distance, level or progress, your zone first; search, fold in a fight, a dungeon or on a flight
- Yards to each quest's next mob, object or turn-in, and who to hand it to
- A button for each quest's usable item, and one key that uses the nearest
- Quest pins on the map and minimap, a ! at quest givers with a quest for you, and your class trainer, flight masters, innkeepers and more in town (off at first while Questie is loaded, which draws its own)
- Where to go: in the quest details, what each objective comes from and its nearest spot; click for a waypoint, right-click for a Wowhead link. Off by default: turn it on with `/meioquests where on` or Where to go in Settings

![Where to go in the quest details: Ghoul Fang drops from Fetid Corpse, 310 yd, and others; Vial of Spider Venom from a Black Widow, 389 yd, and others, each with its coordinates](docs/where-to-go.png)

- Your quests on mob, object and item tooltips; with [Meio Stats](https://addons.wago.io/addons/meiostats), how lucky your quest drops have been

![A mob's tooltip: the quest that needs its Ghoul Fang, 3 of 10, and "Drops: 3 from 20 kills (~7 expected), very unlucky" in red](docs/luck.png)

![Duskwood on the world map: skulls where quest mobs are, bags where quest items drop, a yellow ? at the turn-in in Darkshire, and the town's flight master and inn](docs/map.png)

Also, off at first: a small list with a target button for each mob your quests ask you to kill.

Settings: Esc > Options > AddOns > MeioQuests, or `/meioquests`. New extras start off.

- `/meioquests tracker on|off` - the quest tracker
- `/meioquests sort zone|distance|level|progress` - quest order
- `/meioquests search <words>` - only quests matching every word; no words: all again
- `/meioquests fold` - fold the tracker to its title, or unfold it
- `/meioquests untracked|level|colour|finished|distance|items|star on|off` - untracked quests, quest level, difficulty colour, hide finished objectives, distances, item buttons, the Forever star
- `/meioquests instance|combat|taxi on|off` - fold in dungeons, in a fight, on a flight
- `/meioquests map|minimap|available|questcolours on|off` - map pins, minimap pins, quests to pick up, a colour per quest
- `/meioquests focused on|off` - while a quest is focused, only its pins on the map and minimap (off at first)
- `/meioquests where on|off` - where to go for each objective in the quest details (off at first)
- `/meioquests pins icons|dots` - how quest pins look
- `/meioquests classtrainer|flight|inn|bank|repair|trainers|vendors on|off` - town folk on the map and minimap
- `/meioquests buttons|mark|all|drops on|off` - target buttons, raid icons in the list, targets for all quests, targets for quest drop mobs
- `/meioquests tooltips on|off` - your quests on tooltips
- `/meioquests reset` - put the tracker and the target list back
- `/meioquests settings` - open the settings

## Install

Use your addon manager (CurseForge, Wago), or unzip a GitHub release into
`World of Warcraft\_forever_\Interface\AddOns` and restart WoW fully.

## Feedback

Bugs, ideas or just a thumbs up: leave a comment on the CurseForge or Wago page you got it from. [GitHub issues](https://github.com/MeioNeiz/MeioQuests/issues) are welcome too.

## More Meio addons

[Meio Trainer Compare](https://www.curseforge.com/wow/addons/trainercompare) | [Meio Next Stop](https://www.curseforge.com/wow/addons/leavebutton) | [Meio Auto Rank](https://www.curseforge.com/wow/addons/meio-autorank) | [Meio Meter Hover](https://www.curseforge.com/wow/addons/meterhover) | [Meio Map](https://addons.wago.io/addons/meiomap) | [Meio Alts](https://addons.wago.io/addons/meioalts) | [Meio DPS](https://addons.wago.io/addons/meiodps) | [Meio Nameplates](https://addons.wago.io/addons/meioplates) | [Meio Hub](https://addons.wago.io/addons/meiohub) | [Meio Pets](https://addons.wago.io/addons/meiopets) | [Meio Stats](https://addons.wago.io/addons/meiostats) | [Meio Bags](https://addons.wago.io/addons/meiobags) | [Meio Fixes](https://addons.wago.io/addons/meiofixes) | [Meio Flight Times](https://addons.wago.io/addons/meioflighttimes) | [Meio Tooltips](https://addons.wago.io/addons/meiotooltipfold) | [Meio Autorun](https://addons.wago.io/addons/meioautorunturn) | [Meio Mail](https://addons.wago.io/addons/meiomail) | [Meio QoL](https://addons.wago.io/addons/meioqol) | [Meio TSM Browse](https://addons.wago.io/addons/tsmbrowse) | [Meionomics](https://www.curseforge.com/wow/addons/meionomics) | [Meio Spike Check](https://addons.wago.io/addons/meiospikecheck) | [Meio BiS Extras](https://addons.wago.io/addons/meiobisextras) | [Meio Buff Thanks](https://addons.wago.io/addons/meiobuffthanks) | [Meio Flare Fixes](https://addons.wago.io/addons/meioflarefixes) | [Meio Flare Questie](https://addons.wago.io/addons/meioflarequestie) | [Meio Shards](https://addons.wago.io/addons/meioshards) | [Meio Deaths](https://addons.wago.io/addons/meiodeaths) | [Meio Ding](https://addons.wago.io/addons/meioding) | [Meio Dungeons](https://addons.wago.io/addons/meiodungeons) | [Meio Errors](https://addons.wago.io/addons/meioerrors) | [Meio Escort](https://addons.wago.io/addons/meioescort) | [Meio Guild Race](https://addons.wago.io/addons/meioguildrace) | [Meio Rares](https://addons.wago.io/addons/meiorares) | [Meio Rolls](https://addons.wago.io/addons/meiorolls)

## Licence

[MIT](LICENSE)
