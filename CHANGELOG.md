# 📜 Changelog

## 💎 0.5.1 — A spellbook for your Soulstone

- **Who Gets Stoned?** now matches the Summoning Grimoire: the same dark page, metal corners and gothic title, with a faint Soulstone in its ring behind the names and a magenta gem on the divider. Pointing at a name lights it softly, so the stone still shows through.

## 🔮 0.5 — Keep a stone up

- **A Soulstone icon** you can put anywhere. Shift-drag to move it, and Shift-scroll over it to resize it.
  - **Cracked magenta, pulsing quickly while the cracks flicker like lightning:** no stone at all. Click to make one with your best rank.
  - **Magenta, gently pulsing:** a stone is ready. Solo, a click puts it on you. In a group, a click opens **Who gets stoned?**, a class at a time: priests, then paladins, then druids, then shamans, then everyone else. In a raid it lists the priests, paladins, druids and shamans from the whole raid, 8 at a time, and the mouse wheel scrolls the rest, in a fight too. Anyone too far away or offline is grayed out and can't be picked, so the stone never falls back on you.
  - **Violet** when it's on you, **green** when it's on a party member, with the minutes left on top and seconds in the last minute.
  - **Dimmed** while your next stone is still on cooldown.
  - Rest the mouse on it to see who has it and how long is left.
  - **The same click in a fight.** Make a stone, put it on you, or open **Who gets stoned?** and pick a name, mid-fight too. The list shows who's dead, and how long until your stone's ready. In a fight, WoW won't let addons check your bags, so making a new stone can take an extra click.
- **Reminders, in combat too.** A line in chat when your stone is about to run out, when it runs out, when whoever has it dies (with when your next one is ready), and when that next one is ready. With **Show raid alerts** on (in the Soulstone tab; it starts on), each one also shows as a big line in the middle of the screen. Only you see them.
- **The Summoning Grimoire.** Right-click the minimap icon to see everyone in your group who isn't near you, and where they are. It never reads chat, so it should work inside dungeons and raids too.
  - It looks like a spellbook: a dark page with a faint summoning circle, metal corners and a gothic title.
  - First names only, so a name and a place always fit. Two people with the same first name get as much of the last name as tells them apart. Rest the mouse on a name to see the whole thing.
  - Click a name to target them and start Ritual of Summoning. Names drop off on their own once people show up, and it says "summoning" while one's waiting for them.
  - The chat bubble asks your group "Anyone need a summon?" with one click. Drag the window anywhere; it remembers where. More than 10 names scroll with the mouse wheel.
- **Weapon stone, oil, Demon Armor and Healthstone reminders**, in the new Buffs tab. One quiet line in chat when your Spellstone or Firestone, weapon oil or Demon Armor has 5 minutes left, even when several run low together (it says so if you're out of oil, and when you put on your last charge), and one when you walk into a dungeon or raid without them. Demon Armor also gets a short raid alert at 5 minutes and when it's gone, even right as you get back up after dying. The oil and Healthstone reminders start off. Swapping weapons doesn't count as running out.
- **Icons you can click** when something's gone or has 5 minutes left, with slightly rounded corners, a thin violet edge, the time on them and a soft violet glow. A click makes a stone and puts it on your weapon, puts on the best oil you have of the kind you used last, casts your armor, or makes a Healthstone. The stone icon makes a Spellstone; put a Firestone on once, and it uses those from then on. They stay up in a fight: anything that runs low or drops mid-fight comes up right then, and the click still works. **Adjust icon bar** keeps them all up so you can Shift-drag and Shift-scroll them into place.
- **Sounds, if you want them.** Switch on **Play a sound with raid alerts** in the Soulstone tab: a horn when your Soulstone needs you, a dark warlock impact for bad news, a small bell for heads-ups and Demon Armor.
- **Match Soul Bag** in the Shards tab sets Keep to what your soul bags hold, all of them added up.
- **The title and three tabs on one row:** Shards, Soulstone and Buffs. The Soulstone tab holds raid alerts, their sound, the icon's size, the timer's size and the square behind it.
- **`/mshards stone`** shows what the game lets MaliShards see, to help track down problems.
- **Fast trimming can no longer go one shard below what you keep.**
- **A shorter minimap tooltip** in the Mali family colors: your shards out of what you keep, then the clicks.
- **Right-clicking the minimap icon** now opens the Summoning Grimoire. The **Trim one** button, the macro and the keybinding still trim by hand.

## 🔮 0.4.1 — Say what you keep

- **One word for it: keep.** The window, chat messages, help and the add-on page all talk about how many shards you **keep**.
- **`/mshards keep N`** sets how many to keep. `/mshards set N` still works, and `/mshards keep` on its own tells you the current number.
- **`/mshards log`** lists recent events that got in trimming's way, such as the game blocking a trim, so problems are easier to track down. `/mshards log clear` empties it.
- **A smoother Keep box.** Leaving it empty just puts your number back, with no message in chat.
- **Steadier with other Mali add-ons.** If another Mali add-on that acts on your key presses or clicks runs into an error, MaliShards keeps trimming.

## 🔮 0.4 — Plays well with others

- **Shares your inputs with other Mali add-ons.** Each key press or world click does one thing, so MaliShards and other Mali add-ons that act as you play take turns instead of getting in each other's way.
- **Trim as you play never switches itself off.** A blocked trim just waits for your next input. If trimming is blocked several times in a row, you get a warning in chat, at most once every five minutes.
- **New logo** to match the rest of the Mali family.

## 🔮 0.3 — Trim as you play

- **Trim as you play.** Each key press and each world click out of combat trims one excess shard, and your keys and clicks work exactly as usual. On by default; switch either off in the window, or with `/mshards keys` and `/mshards clicks`.
  - Never trims in combat, while typing, with something on your cursor, or when you have no more than you keep.
  - If the game blocks either option, it switches itself off and tells you.
- **Fast clicking can't trim too far anymore.** Spamming the button or macro used to trim past what you keep, because bags update a moment after each delete. MaliShards now counts what it has just trimmed and stops exactly at the number you keep.
- **A new window in Mali Style.** Soulstone colors, your shard count front and center, a gauge that shows how far over you are, arrow buttons for **Keep**, and switches for **Trim as you play**.
- **New icon** in the AddOns list, the window and on the minimap button, which now sits in the standard round minimap border.
- **New default: keep 16 shards.** Your own setting carries over if you've changed it.
- **The macro is made once.** It's created on your first login, as before. If you delete it, it stays deleted; **Create macro** or `/mshards macro` brings it back.
- `/mshards minimap` now hides or shows the icon right away, no `/reload` needed.

## 🔮 0.2.3.2 — Right-click to trim

- **Right-click the minimap icon** to trim one excess shard. Left-click still opens the settings, and the tooltip now lists both.

## 🔮 0.2.3.1 — Keybinding fix

- **The keybinding shows up where it should,** under **MaliShards** in the Keybindings menu, as **Trim Soul Shard**.

## 🔮 0.2.3 — First release

- **Choose how many Soul Shards to keep.** Each press of the **MaliShards** macro, or of `/mshards delete` in your own out-of-combat macro, trims one excess shard until you're down to what you keep.
- **A minimap icon** opens the settings, and `/mshards help` lists the commands.
