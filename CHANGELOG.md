# 📜 Changelog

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
