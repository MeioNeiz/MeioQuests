# MeioQuests

## 0.7.1

- Fixed: which quests to pick up count as trivial (the grey "!") now follows the game's own
  level range. It was always 8 levels, whatever your level

## 0.7.0

- New, off at first: Where to go, in the quest details on the world map. Under each objective:
  the mobs, chests, objects or vendors it comes from, with the nearest spot's zone, coords
  and yards. Click one for a waypoint and its map; right-click for a Wowhead link to copy
  (`/meioquests where on`, or Where to go in Settings). Needs Questie or QuestieDB
- Fixed: with two quest mobs of similar names ("Young Night Web Spider" and "Night Web
  Spider"), finishing the first also dropped the second from the pins and yards

## 0.6.3

- Quests to pick up: once you've talked to a quest giver, the map and minimap stop showing
  the quests they didn't offer you (as Questie does). They come back after you level up or
  hand in a quest. Grey quests are never hidden

## 0.6.2

- New setting, off at first: "Focused quest only". While a quest is focused, the map and
  minimap show only its pins; quest givers and town folk stay (`/meioquests focused on`)
- Non-English clients: target buttons, near highlights and tooltip lines now find quest
  mobs (the kill line's translated "slain" was kept on the name)

## 0.6.1

- Settings: "Mark quest mobs" is now "Raid icons in the list", which is what it does:
  Forever doesn't let addons put raid marks on mobs

## 0.6.0

- First release: quest tracker, item buttons, map and minimap pins, town folk, quest
  tooltips and quest drop luck (with Meio Stats)
- The target button list is off at first; turn it on in Settings or with
  `/meioquests buttons on`
- With Questie: your drop luck goes on the end of Questie's drop rate line on mob tooltips
  ("[40%]  you 22% (12 from 55 kills), very unlucky": your rate always, the verdict once
  it means something; Shift: how you compare with other players)
- Quests to pick up leave out ones you can't get there: unfinished quests, quests started
  by an item, Children's Week and other event quests, the weekly fishing tournament,
  Season of Discovery's Nightmare Incursion missions and library book hand-ins
- For other addons: `MeioQuestsAPI` (IsAvailable, GetAvailable, AvailableInZone,
  OnAvailableChanged): which quests you can pick up now, by the same rules as the map's !
