# Changelog

## Unreleased

- **Level on the bounty board, and sort by it.** The WANTED tab now has a Level column, for the players' bounties on top too, and both WANTED and Bullies sort by level: click Level for the highest first, again for the lowest, to find the ones who do not outlevel you. A skull or a level never seen counts as the highest. (Thanks to the player who asked.)

- **Sharing goes on when the server keeps you out of the channel.** Some days WoW Forever stops letting a character into HeadHunter's channel (a server problem with player channels that players have reported since November): you were let in for a few minutes, taken out again, and shared with nobody outside your group. HeadHunter now stays out of the channel while the server refuses it, instead of trying again and again, and uses it again as soon as it works, and keeps sharing with the players it last saw there (up to 3 days back). It no longer stops using the channel for the session after being out for a moment, no longer joins and leaves placeholder channels at every login, leaves its backup channel when it is not using it, and `/hh sync` shows the last thing the server said about the channel.

- **Back in the sync channel by itself.** WoW Forever's server sometimes takes you out of HeadHunter's channel, and until now you stayed out until your next /reload or login, sharing with fewer players. HeadHunter now looks every minute and joins again at once, waiting longer between tries (up to 15 minutes) when the server keeps taking you out. `/hh sync` says how often it happened.

- **No more players from other realm types.** On WoW Forever, players on RP-PvP and Normal realms got WANTED players, bounties and alerts from the PvP realm, people they could never meet: whispering them said "There is no person by that name playing". When you play a realm type other than PvP, HeadHunter now stays off the PvP realm's channel, takes passed-on records only from players on 1.4.6 or newer, and once clears the deaths, catches and bounties other players passed on to you before (your own stay; the rest comes back from players on 1.4.6 and from the website). Whispers and group messages are checked for the realm type too.

- **A burnt WANTED poster.** The poster in the HeadHunter window and the Raise a glass poster now have a western burnt edge on lighter paper. The Raise a glass poster has one button: Raise a glass. The x lets it go, and it still closes itself after 30 seconds.

- **Bounties up to 40 gold.** A bounty can now be 2g to 40g (was 15g), and every bounty amount, on posters, in the lists and in chat, shows the game's gold coin instead of a "g". Players on an older HeadHunter do not see bounties over 15g until they update.

- **Vendetta.** Every enemy player who hit you in a PvP death, the killer and everyone who helped, is now your Vendetta: red crossed swords above their head, a "Vendetta" line on their tooltip, and an alert when they come near (at most once every 5 minutes each). Bring them down, alone or with your group, and you see "Vendetta served"; otherwise it ends 30 days after their last hit on you. Battlegrounds, arenas, dungeons and raids do not count. In My deaths, click a death to see everyone who hit you, and click a name to open their poster. Both the alert and the mark can be turned off in the options. Only you see your Vendettas: nothing is shared.

- **No more Mind Control errors in combat.** On WoW Forever, 1.4.2 showed an error on every aura change during a fight, because the game hides the details of what changed. HeadHunter now reads your auras instead. When the game also hides which spell an aura is, it asks the game whether you are Mind Controlled, so a charm is still seen in combat and never ended too early.

- **A gang kick holds.** A player who accepted your invite in game but whose HeadHunter Sync never told the website stayed in your gang after you kicked them: once the website answered, the invite brought them back at the next login. A kick now always wins over an earlier invite of the same player.

- **Remove your bounty.** On the poster of a player you put a bounty on, the button now says Remove my bounty, as long as nobody has claimed it. It asks first, and its tooltip says how it spreads: players online with HeadHunter stop seeing it within seconds, others after they log in or sync, and older HeadHunter versions may show it until it runs out. A kill before you removed it still claims it; nobody can claim it after.

- **One catch per bounty target.** A player who is not WANTED but has a gold bounty on them now counts as your catch once a week, as the bounty is claimed once. Bringing them down again for the same bounty no longer sends a new catch each time; you see "No catch: you brought ... down for their bounty less than 7 days ago" instead. A WANTED player is caught every time, as before, and catching someone while they were WANTED does not stop a bounty catch of them later. Bringing down the target of your own bounty is no catch and earns no bounty points, and your bounty keeps running for the others.

- **Mind Control deaths count.** A priest who Mind Controls you and walks you off a cliff, into lava or into mobs now gets the kill, when you die while controlled or within 5 seconds after. On Classic Era the combat log names the priest. On WoW Forever HeadHunter knows him when he has a nameplate or is your target; if not, the one enemy priest you saw in the last 10 seconds gets it as a likely kill, and with two or more priests nearby nobody does. Other debuffs alone still never make a death PvP.

- **Bounty by their level now.** Bringing down a Bully, a WANTED player or a bounty target is judged on the highest level you saw them at (target, mouseover, nameplate or your group's target), not the level of an old kill. A Bully killed at 59 by a 60 no longer counts as 10+ levels below you, and a player shown as ?? never does. A WANTED player you see as ?? is too high for you to join a posse against, as when a death report shows them as ??.

- **A one-shot from stealth is recorded.** On WoW Forever, when the game hides who hit you in the death recap but still names the player, HeadHunter now counts your death when that player is of the other faction. A death HeadHunter does not record now says why in `/hh log`: no enemy player in the death recap (with the last hit), or no recap and no enemy seen; the log also says when HeadHunter pauses in a dungeon, raid, battleground or arena, where nothing is recorded. Send us a screenshot of it if a death goes missing.

- **Your pet's kills count.** On WoW Forever, a Bully or WANTED player your pet was fighting now counts as yours when they die, even with no nameplate and not your target, as long as the game gives you honor for the kill. Before, a pet's kill counted only when you could see the enemy's nameplate or had them targeted. Your pet must have been on them in the last 15 seconds.

- **Each realm type keeps to itself.** On WoW Forever, HeadHunter now asks the game which kind of realm you play on (PvP, Normal, RP, RP-PvP or Hardcore) instead of guessing, so an RP-PvP character no longer gets the PvP realms' WANTED, Bullies and other website lists, and no longer hears PvP players' records on the sync channel. Each realm type has its own hidden sync channel; for now non-PvP characters also listen on the old one, so players of your realm type who have not updated yet are still heard; players there whose realm type is another, or cannot be told, are not. If the game is slow to say the realm type at login, HeadHunter asks again for half a minute and then moves to the right channel. When the website does not know your realm type yet, you see "Website lists are not available for this realm yet" instead of another realm's lists. What the addon saved from the website is loaded again once, from your realm type's lists only; what you recorded in game stays. Website records from another realm type are cleared even while the website has no lists for yours yet. `/hh probe` tells the realm type the game gives.

- **No more error on a whisper during a tournament.** A whisper the game keeps hidden from addons could stop the "ready" check of a tournament match with an error.

- **Levels 51 to 60 duel as one bracket.** A duel counts on the Duels list when both players are level 51 or higher, however many levels apart they are, so a 51 who beats a 60 gets the win. Below 51 the players still have to be at most 5 levels apart.

- **Real kills on gold bounty rows.** A player with a gold bounty who is not WANTED showed 0 kills on the WANTED tab. The row now shows the kills and level the website knows, or "-" when it does not know them.

- **A posse join is worth 0.1 bounty.** Joining a posse now adds 0.1 to your bounty instead of 1, and declining one takes 0.1 instead of 1. Catches, bounty kills and punished Bullies are worth what they were. Your saved joins and declines count at the new worth too, the same as on the website, so your total and rank may drop a little.

- **Sort by the newest kill.** On WANTED, click a column header to sort by it (Last kill puts who is killing right now on top), and click it again to turn the order around. Every header that sorts has an arrow, bright on the column the list is sorted by, pointing down or up. Bullies has a new Last bully kill column, and it and Bully kills sort the same way. Each tab remembers its order. Bullies, My deaths and Gang now show just the level: the race and class are the icons next to the name.

- **No more "HeadHunter tried to call a protected function" when opening the map in a fight.** The PvP and DUELS marks on the map changed how they take clicks while you were in combat, which the game blocks. Now they wait until the fight ends.

- **The right crest for Skyborne.** Skyborne play on both sides, so a Skyborne outlaw could show the crest of the faction you fight against instead of their own, and sit in the wrong faction's WANTED list. The side the website knows now comes first, also on Busted and Punished.

- **No more catches of your own faction.** On WoW Forever, a WANTED player of your own faction who died near you, while you earned honor for another kill, could count as your catch and show on Busted. Only the other faction's players count now.

- **No fight alerts about your own group.** A fight a group member was in could still pop up as "Fight nearby" (naming them under Fighting) a minute after their last fight message, while someone else fought on there. Now it stays quiet as long as they are named in that fight, and also for group members without HeadHunter that other HeadHunters see fighting with them.

- **No more "script ran too long" when opening the window.** With many glasses raised in your saved data, opening the window or the Busted and Punished lists (in a dungeon fight most of all) could stop with that error. Each catch now finds its glasses at once instead of going through all of them.

- **Report a bug from the window.** A blue bug next to the Options gear gives you the link to the new bug report page on headhunterwow.com, with your game and addon version filled in. The Options gear is now the gold cog of our GudaBags addon.

- **The Post a bounty button says why it cannot post.** On the poster of a player who killed you or helped to, the button used to vanish when you could not post, so it looked like there was none. Now it stays, greyed out, and hovering it says why: they killed you more than 24 hours ago (and how long ago), you already have a bounty running (one at a time), or you posted one less than 30 minutes ago (and when to try again). Players who never killed you still have no button.

- **Move the Raise a glass poster, and hear a cheer.** Drag the poster anywhere on screen and it shows there from then on. When the poster shows, and at the first glass raised to one of your catches, a crowd of your faction now cheers instead of the map ping. All the glass options are on their own "Raise a glass" tab in Options now: "Glass poster place" (Move shows a sample poster to drag, Reset puts it back above the middle), and a switch for each cheer, so you can mute the poster's cheer and keep the one for your own catches.

- **Fights near you.** A fight or a gank close to you in your zone, a 1 vs 1 too, now pops up with how far and which way it is ("Fight nearby: 1 vs 1, 150 yd east"). Help shows the way and asks a HeadHunter there for an invite. Set how near (100 to 500 yards, 250 by default) or turn it off under "Alert fights near me" on the PvP tab of the options.

- **Bounty kills say so.** Killing a player with a gold bounty on them is a catch, and it used to show on Busted with a WANTED mark they never had. Now a bounty kill shows a gold coin instead, says "Bounty kill · 12g bounty claimed" when you hover it, and its Raise a glass card reads "Brought down by Kestrel, who claims a 12g bounty" under BOUNTY. A WANTED catch with a bounty on top keeps WANTED and adds the gold it claims.

- **A gold coin on players with a bounty.** Every player someone put a gold bounty on now has a gold coin above their head, WANTED or not, right after the WANTED mark, so hunters spot them at a glance. Hover them for the gold and who posted it. Turn it off under "Show gold bounty marks" in Options.

- **The Bully mark lasts 10 days.** A Bully used to stay on the list for 30 days after their newest lowbie kill. Now it's 10, so a player who stopped ganking lowbies leaves the Hall of Shame sooner. Each new lowbie kill starts the 10 days again.

- **No alerts about your own party's fight, and no stale alerts.** A party member fighting there keeps your alerts about that fight quiet at any distance, also while you run back from the graveyard (a raid member only when near you, as a raid spread over a zone fights several fights). An alert now needs an enemy seen fighting, or a death, in the last minute, and it names only the enemies of the last two minutes, so it never sends you to a fight that is over.
- **Lighter still in busy places.** Website lists other HeadHunters share, catches and new duels no longer make HeadHunter work everything out again, players passing by are forgotten after 10 minutes, and PvP pings from others cost about half as much. `/hh debug memory` says when a recount is running, as its numbers are higher until it ends.
- **Much lighter with many reports.** Every new death report made HeadHunter work out WANTED again for every player it knew, and every new player you saw made it look through all your stored reports. With thousands of reports, as on a busy realm, that showed as 100+ MB in memory meters and small stutters in cities. Now only the players a report is about are worked out again, and a new face only touches the reports that need it: a new report went from about 26 MB of throwaway memory to almost none.

- **Only real fights count.** An enemy player who only had you targeted used to make you a fighter in a PvP area, so a group member killing mobs next to you could get a Skirmish alert about "your" fight. Now you count only once you hit an enemy player, one hits you, you heal someone who is fighting, or someone dies. On Classic Era this is known at once from the combat log. On WoW Forever, where addons can't read the combat log, HeadHunter asks the game's damage meter when your combat ends whether a player hit you, so your fight is shared a few seconds late. Duels never count.
- **No alert about your group's fight.** A group member near you who is fighting there keeps your alerts about that fight quiet, as your own fight does.
- **Enemy healers count.** An enemy in combat who has a player fighting you targeted, like a priest healing the rogue on you, now counts as fighting on the map.
- **Wars say who really fought.** Each player in a war record now says whether they were seen hitting the other side. The website counts those, and shows players who were only seen nearby apart.

- **"Fair fight" is now "Even levels".** The label only ever checked that the killer was within 3 levels of you and that nobody else joined in. It never saw your health, the mobs on you or camping, so calling it fair promised too much. It now says what it checks, in plain white instead of green.
- **Pressed.** When an enemy player catches you already low (50% health or less) or while mobs are on you, the death says so: "Even levels · Pressed (20% HP, mobs)". It shows wherever the death does, also on the killer's WANTED poster, and such a kill no longer counts toward Gunslinger. On WoW Forever HeadHunter reads it from the death recap, which keeps only your last few hits, so it says nothing when it can't tell how the fight started. A bounty after a death on mobs now starts on "Ganked me while I fought mobs".
- **Camped.** Die to the same player again within 10 minutes and the death says so: "Even levels · Camped (3 deaths in 6 min)", next to whatever else it was. You see it in chat, in the report popup, on your deaths tab and in `/hh deaths`, and everyone sees it in the recent kills on that player's WANTED poster. If someone camps you, put a bounty on them: "Camped me" is the bounty's first reason.
- **Camping is no Gunslinger.** Gunslinger, the badge for players who mostly win fair 1 vs 1 fights, counted every kill. Killing the same player three times while they ran back from the graveyard made you one. Now one victim counts once an hour. The website counts the same way.
- **Healers count on Classic Era.** An enemy who healed or buffed your killer, or stunned, slowed or feared you, within 15 seconds of your death is now an assist, so the death shows "Duo (2 vs 1)" instead of a 1 vs 1. They only count next to a player who hit you: a debuff alone before a mob kills you is still not a PvP death. On WoW Forever the game doesn't let addons read the combat log, so HeadHunter only knows who hit you there and still can't see healers.

- **Fixed: a 1 vs 1 shown as 2 vs 2.** Players who weren't in the fight were counted in PvP areas: an enemy who only had you targeted, a player of your faction fighting a mob nearby, and you twice after dying in the fight. Now only players fighting the other side count, and pets never did.
- **Great War and how far PvP alerts go.** A fight of 15 or more on each side that lasts 10 minutes becomes a Great War (4 fires); one HeadHunter there is enough for everyone to hear of it. A Skirmish is now said only in its own zone, a Battle also in the zones bordering it, and a Warzone or Great War on the whole continent: a far Battle may be over before you get there. On the world map a Skirmish shows only in your own zone and a Battle or bigger on the whole continent, so far-away small fights no longer fill it. Both are on the new **PvP** tab in Options: "PvP alerts reach the whole continent from" (Battle, Warzone, Great War or Never; Warzone by default) and "PvP map marks reach the whole continent from" (Skirmish, Battle, Warzone, Great War or Never; Battle by default), together with the PvP areas per zone, how long they stay on the map and the invite whisper. Every choice in Options is now a dropdown, like other addons' settings, instead of a button you click through.
- **Fixed: "Help on the way" from a player already in the fight.** A player who joined your fight and then pressed Help on its alert, or anyone in your group, was announced as coming to help. Now only players outside your group who aren't in the fight yet are.
- **Your layer is known far more often.** HeadHunter learns your layer from NPCs, and forgot it after a minute, so in a PvP fight (only players around) it was almost always unknown. It now keeps it until something can move you: another zone, a loading screen, joining or leaving a group, or the game moving you. Pets and totems no longer give a wrong layer. On Classic Era, Nova World Buffs' layer number is used when it's installed. On WoW Forever every player now reads their own private numbers from NPCs, so HeadHunter no longer shares them with other players or the website. There `/hh layer` now finds your layer at all (it read the wrong part of an NPC's ID), and keeps the first number until you move: every NPC has its own number there, so another addon may show a different one.
- **Duel layers on WoW Forever.** Since a game update every NPC on Forever has its own layer number, so the duel mark listed one "layer" per HeadHunter, even when they stood together. Now HeadHunters who see the same duelists count as one layer, named Layer A, Layer B and so on: two duel groups at the Orgrimmar gate on different layers show as two rows, and a click or the Shift-right-click menu asks a HeadHunter on the one you want for an invite. A layer says "your layer" when you can see one of its duelists.
- **DUELS marks click like PvP marks.** On the zone's map a click (no longer Shift-click) whispers a HeadHunter there for an invite, Shift-right-click still lets you choose the layer, and the new Ctrl-click gives the way to the duels, also from the continent map.
- **PvP marks show the layer, and Ctrl-click gives the way.** Hover a PvP area on the map: it says "Your layer" when you can see one of the players in that fight (on Classic Era also the layer numbers of the HeadHunters there). On a zone's map, click a fight of 2 fires or more (or a Skirmish in the zone you are in) to whisper a HeadHunter there for a group invite, and Ctrl-click it for the way there, like the game's own map pins. On the continent map a click still opens the zone and Ctrl-click gives the way; whispers only come from the zone's map. A HeadHunter whose layer isn't known is asked too, unless you can see them. The map now asks a HeadHunter who fought there in the last 5 minutes, not only one fighting this very minute; the Battle popup's Help still asks only players fighting now.
- **1 vs 1 on the map.** A fight too small for a Skirmish, like a 1 vs 1, now shows on the zone map for the players in that zone, without an alert.
- **Gang chat in your own colours.** Gang chat is now light green by default, and its colour is the gang channel's colour in the game's chat settings (right-click a chat tab, Settings, Channels): change it there and HeadHunter keeps it, even when the gang moves to a new channel after a kick. Names show in class colours; turn that off with the channel's "Color names by class" in the same place. `/hh gang color` still works and sets the same colour.
- **`/gg` for gang chat.** `/gg hello` sends to your gang like `/gang hello`, and `/gg` and a space switches your chat box to gang chat. If another addon already uses `/gg`, HeadHunter leaves it to that addon and `/gang` still works.
- **Write your own invite whisper.** When you join a posse or press Help on a fight on another layer, HeadHunter whispers that player for a group invite. Under "Ask for an invite on another layer" in Options there is now a text box with that whisper: change it to your own words, or clear it to go back to HeadHunter's. The box is greyed out while the option is off.
- **Fewer hidden whispers to strangers.** On WoW Forever, HeadHunter sends a hidden addon message to a nearby player of your faction from another home server to find other HeadHunters. A player who doesn't answer (no HeadHunter) is no longer asked again, and at most 2 players a minute are asked. The game's "No player named X is currently playing" line no longer shows in chat after any of HeadHunter's hidden messages.
- **Up to 3 PvP areas per zone.** Busy zones like Stranglethorn Vale often have several fights at once. Each fight now gets its own red area on the zone map, with its own alert, Help and Ignore, instead of one area for the whole zone. On the continent map each zone has one mark: hover it to see its fights, click to open the zone. Choose 1 to 3 areas per zone in Options > Display.
- **PvP areas leave the map sooner.** A PvP area now goes 5 minutes after the last fight in it (it was 10), so the map shows the fights going on now. Choose 3 to 10 minutes in Options > Display.
- **Raise a glass in the middle of the screen.** The card that asks you to raise a glass to another HeadHunter's catch now shows in the middle of the screen, a little above your character, instead of under the minimap, where it was easy to miss.
- **Fixed: fights at dungeon entrances missing from the zone map.** A fight near a dungeon entrance, like Gnomeregan in Dun Morogh or Razorfen Downs in the Barrens, showed a mark on the continent map but not on the zone map. It now shows on the zone map too.
- **Fixed: Help asking a player whose fight was over.** Help on a PvP area asked the newest fighter of the last 5 minutes for a group invite, even when they had already won or left. It now asks only a fighter still fighting there.
- **Works with TacoTip.** TacoTip redraws player tooltips and removed HeadHunter's lines: WANTED, bounty, gang, duels and the worn buckle. HeadHunter now adds them back under TacoTip's lines.
- **Fixed: stutter in busy cities.** With many players around, like at the Stormwind bank, every nameplate that came into view made HeadHunter go through the whole WANTED list to find out if it needed a mark, and turning the camera made the game stutter. It now finds the player at once.
- **Faster around many players.** The check for unpaid bounties (the white feather on Deadbeats) ran through every bounty claim HeadHunter knows for each player you saw or pointed at. It now looks up only that player's claims.
- **No stutter with long Bully lists.** HeadHunter Sync can now bring thousands of the website's Bullies, so more of the Bullies you meet can be Punished. Updating the lists is spread over several frames, and the Bullies tab opens at once however long it is.
- **Fixed: no Punished on WoW Forever.** Killing a Bully or the other faction's Deadbeat who was not WANTED never counted as Punished on WoW Forever, because HeadHunter only watched WANTED players die. It now also watches Bullies and Deadbeats on your target and nameplates, and a kill the game gives you honor for is Punished.

## 1.1.1

- **Fixed: shared records lost after a busy moment.** When many records were passed on at once, some whispers that did not fit the send limit were thrown away, so some players never got those kills, duels or alerts. They now wait and go out a moment later.
- **Bullies for 30 days.** A kill of a much lower or grey player now marks the killer as a Bully for 30 days, not for good. The Bullies tab counts only the last 30 days' bully kills, and the mark ends by itself 30 days after the newest one. Bullies with as many bully kills are listed newest bully kill first, then by name.

## 1.1.0

- **Fairer duel ranks.** The ranking now counts one result per opponent per day: whoever won more of that day's duels against the same player gets one win, the other one loss, and an even day counts nothing. Fled duels no longer count for the rank. The Duels tab, tooltips and `/hh duels` show this ranked record and, next to it, your record of all duels, fled ones included.

## 1.0.9

- **Fixed: a PvP alert about your own fight.** When your partner kept chasing the enemy you had both fought, their updates made HeadHunter announce that fight to you a minute later. A fight with another enemy in the zone is still announced.

## 1.0.8

- **Bounties for everyone.** Players with HeadHunter Sync now share the website's running bounties in game, so players without the sync app see them on the WANTED tab and can claim them too. A bounty shows once two players vouched for it, or its owner did.
- **Fixed: a bounty on the website missing from the WANTED tab.** A copy that only one other player had passed on could hide the website's copy.
- **Faster Bounty board** when many bounties are running.

## 1.0.7

- **Fixed: raid marks and other slash commands blocked.** Since 1.0.0, HeadHunter could make the game block slash commands typed in chat or run from macros, such as `/tm` (raid target icons, used by RestedXP's targeting macro), with the message "HeadHunter has been blocked from an action only available to the Blizzard UI." Thanks to the player who found the cause.

## 1.0.6

- **Your chat channels keep their numbers.** HeadHunter now waits until all your channels (General, Trade, LocalDefense, LookingForGroup and your own) are back after logging in, and joins its hidden channels after them, so it never takes /1 or /2 from them.
- **Fixed for players who already had it:** if an older version left HeadHunter's channels at /1 or /2, they move behind yours. Your own channels are never moved.

## 1.0.5

- **Quiet players get shared records too.** Each HeadHunter now says hello to the others in the channel once per session, so players who rarely fight are known and receive kills, duels and alerts like everyone else. Records also travel one step further, so about 96% of players get each one instead of 80%.
- **PvP alerts:** a fight next to you is announced even when you're fighting a mob nearby, or fought in that zone a few minutes earlier. Before, HeadHunter thought you were already in that fight and stayed quiet.
- **Chat channels:** the HeadHunter and gang channels now join after the game's own channels, so General stays /1.

## 1.0.4

- **Sharing works again on WoW Forever.** Since the launch, the server silently refuses addon messages on the HeadHunter channel, so deaths, WANTED, duels and alerts only reached your group. HeadHunter now shares them by whisper with the other HeadHunters in the channel, who pass them on. Everyone on 1.0.4 shares with everyone else on 1.0.4, so please update.
- `/hh sync` says when the server refuses the channel, and shows the new sharing with its counters.
- The online count and the Gang tab's online status come from the channel's member list.
- HeadHunter now tells you in chat when a newer version is out, once it hears it from two other players. From this version on, every update announces itself.

## 1.0.3

- **Gang waiting time:** coming back to the gang you left or were kicked from needs no wait (a kick by mistake, or a re-invite to fix gang chat). Joining or making another gang waits **1 hour** (it was 24 hours).

## 1.0.2

- **Gang tab in the Social window.** WoW Forever's Social window now has a **Gang** tab under Raid, with your gang's members, their class, level and online status, and Invite, Leave or Create gang. It works in the new side-tab window and in the older one, and it is on for everyone (turn it off with `/hh gang socialtab off`).

## 1.0.1

- **Gang chat works on WoW Forever.** The game refused the gang channels of 1.0.0 ("Invalid channel name"), so nobody got into gang chat. Gangs now get valid channels: a new gang has its chat at once, and a gang made with 1.0.0 gets its chat after one HeadHunter Sync and a reload.
- Gang chat goes into the main chat window once the game has joined it, and a refused join now says why in chat.

## 1.0.0

HeadHunter 1.0 for the WoW Forever release. Everything since 0.5.0:

### Gangs

- Friends can play under one **gang** name, up to 20 members, with one leader. Create one with **Create gang** or `/hh gang create <name>`, invite with **Invite target**, and accept the popup. A gang works at once, with its chat, and no reload; the website checks and keeps it, so every member needs **HeadHunter Sync**, and it shows "not on the website yet" until the next sync. A name someone took first gets a number, and the leader may rename it.
- The new **Gang** tab in the HeadHunter window lists your gang with class, level and online status. Right-click a member to whisper, invite to group, or as the leader hand over the lead or kick.
- **Gang chat**: `/gang <text>`, or `/gang` and a space to switch the chat box to it, like guild chat. Its lines show as [Gang] and can go into any chat window or tab.
- Tooltips show "Gang: <name>", and the website has a Gangs ranking and a page for each gang.
- Gang rules: a name is unique on your world, and after leaving a gang you wait 24 hours before joining another.
- The kill made by 3 or more attackers is now called **Pack** (it was Gang).

### WANTED and justice

- A WANTED player now needs kills on **at least 2 different players**, and one player's deaths count at most 3 times an hour. Nobody can make someone WANTED alone. Kills, totals and badges still count every death.
- **Punished:** Bullies and Deadbeats brought down while not WANTED are recorded, shared and shown next to Busted, with a PUNISHED popup, and they take glasses too.
- Joining a posse needs the outlaw's level window, from the popup and from the poster. A player far below cannot join or earn the +1.

### One world for every HeadHunter

- HeadHunters of every home server share one world through group bridges and nameplate links. A group always shares over party or raid, and a blocked channel is said only once.
- The website's lists are shared in game, and duel spots from one HeadHunter reach everyone and stay for 5 minutes.
- Each home keeps its own region, so a player on two regions is never filed in the other.

### Map

- Our map marks sit above other addons' marks. Shift-click to use them; a plain click goes through to the map.
- An invite whisper from the map is opened for you to send, at most once an hour per HeadHunter, and duel invites only from their zone.
- A war says whether you were in its zone. Group members far away are not counted in the fight, and Underdog is a 1 vs 1 win only.

### Classic Era

- HeadHunter runs on **Classic Era** again, in game only: the website and HeadHunter Sync are for WoW Forever.
- On Classic Era your death report goes to every HeadHunter on the realm with your Release Spirit, Reincarnation, resurrection or corpse click. The Report popup only asks once you are alive.
- A hunter's Feign Death is never busted, and a hunter and their pet count as one attacker.

### Releases

- Every release is uploaded to Wago, and to CurseForge.

## 0.5.0

This update covers everything since 0.3.6. Big fights now have a beginning and an end, duelers can find each other across layers, the Bounty board has new tabs, and HeadHunter runs smoothly even in the busiest dueling spots.

### Wars and PvP areas

- When a zone starts burning on the map, HeadHunter follows the fight as a **war** until it has been quiet for 10 minutes. It keeps who fought on both sides, the layers they were on, and your honorable kills and deaths. The HeadHunter website shows each war with both sides.
- Your honorable kills are kept by zone and time, so the website can show how a fight went. `/hh hk` shows yours from the last 24 hours.
- A PvP area of 2 or more fires can be clicked on the map: you get the way there, and if the fight is on another layer, a whisper to a HeadHunter there asking for an invite.
- PvP areas show crossed swords, leave the map 10 minutes after the fight, and only count enemy players who fight your side.

### Duels

- **Duel spots:** where at least 5 players have dueled 10 times in 20 minutes, the map shows a duel mark with every layer. Click it for an invite whisper to a HeadHunter on that layer.
- The Duels list shows the best **300 duelists of each faction**, with an All, Alliance and Horde switch. Every duel still goes to the website, which ranks everyone.
- Search finds any duelist, also past the top 300. They show without a place, and so does their title in tooltips, for example "Quickdraw (+2)".

### Bounty board and Busted

- **Bullies** and **Deadbeats** have their own tabs on the Bounty board, and every tab has a search box and race, class and faction icons.
- The new **Busted** tab lists every catch, with who made it and where, including the website's catches.
- **Raise a glass** to a catch in the Busted list. The hunter gets a chat line and a poster under the minimap, and the **Barflies** view shows who raised the most.
- Players' gold bounties from the website show in game and can be claimed. A claim only makes someone a Deadbeat when another player saw it, and everyone can see who saw each claim.
- A WANTED player now needs **5 kills in 20 minutes** (was 4), and Ganker starts at 5.

### Screenshots

- With HeadHunter Sync installed, HeadHunter takes a screenshot of each PvP death and catch for the HeadHunter admins, as proof. It is on by default and can be turned off in the options. Only the middle of the screen is sent.

### Fairness

- Deaths shared live that arrive more than an hour late no longer count.
- Data from the login catch-up only counts once a second player has it too.
- A HeadHunter who sees a hunted player die tells the others where and when, and sightings of outlaws move the map skull and the posse waypoint.
- HeadHunter stops listening in battlegrounds and other instances.

### Window and speed

- Dueling zones no longer freeze the game. The duel lists are only counted when the Duels tab or a tooltip needs them, and a little at a time.
- The window opens quickly and lists everyone on every tab, not just the first 300.
- Resize the window from its bottom right corner.
- List tooltips open at the mouse, and clickable names in alerts are in the whisper color.

### Fixes

- A hunter and her pet count as one attacker in a WoW Forever death report.
- A player's race, class and level are kept when a report names them twice.
- Our own sighting of a player beats what reports say about them.
- PvP scan and sync messages go to the log only, never to chat.

## 0.3.6

This is a big update. Tournaments now come to the game from the HeadHunter website, and organizers can run matches right in the addon. Catches are also fairer when you fight in a group.

### Events

- The window is better organized. There are four sections now: **Bounty board**, **Duels**, **Events** and **Me**, each with its own small tabs.
- **Events** lists the tournaments on your realm, sorted into **Ongoing** and **Upcoming**.
- Click an event to see its rounds: who plays who, the scores and the winners. It opens on the round being played now.
- **Copy link** gives you the event's page on the website. Press Ctrl+C and paste it in your browser.
- Players show their race and class icons, and their names are in class colors.
- Events are made on the website. The Events list has a **Create an event** button with the link to copy.
- The match for 3rd place and matches where a player did not come are now easy to read. Move your mouse over a match to see all the details.

### Running a match (for organizers)

- The host and co-organizers can **Call** a match. Both players get an alert and a whisper, and they have 3 minutes to get ready. Players without the addon get the whisper too, and they can answer "ready".
- Players click **Ready**, then **Duel**. Each duel between them counts as a game of the match (Best of 1, 3 or 5).
- When the match is decided, the organizer checks the score and clicks **Confirm**. Every HeadHunter nearby sees the bracket move on at once.
- If a player is not ready after 3 minutes, the organizer can give the match as a no-show or call it again.
- The organizer can also set or change a result by hand.
- **Sync to website** sends your confirmed results to the website. It reloads your interface quickly, then HeadHunter Sync uploads them a few seconds later. You need HeadHunter Sync 0.2.1 or newer for this.

### Marks above the head

- WANTED players show the HeadHunter mark above their head.
- Players in the Hall of Shame show a white feather.
- Tournament hosts and co-organizers show a sheriff star, also in tooltips and chat.
- You can turn each mark on or off in the settings.
- `/hh organizers` lists the organizers the addon knows.

### Catches and alerts

- You no longer need the last hit. If you, your pet or your group hit a WANTED player in the last minute and someone else kills them, it still counts as your catch.
- On WoW Forever, a group kill now counts through the game's "honorable kill" message, even if the WANTED player was not your target.
- When you spot an outlaw, HeadHunters nearby are told too. It is limited, so nobody gets spammed.
- Click a fighter's name in the skirmish line in chat to whisper them.

### Fixes

- Each character now sees only its own deaths and has its own bounty.
- Duel witnesses find the level of both players more often.
- The result menu in the event view now shows its choices.
