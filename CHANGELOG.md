# 📜 Changelog

## 🔮 0.4 — Plays well with others

- **Shares your inputs with other Mali add-ons.** Each key press or world click does one thing, so MaliShards and other Mali add-ons that act as you play take turns instead of getting in each other's way.
- **Trim as you play never switches itself off.** A blocked trim just waits for your next input. If trimming is blocked several times in a row, you get a warning in chat, at most once every five minutes.
- **New logo** to match the rest of the Mali family.

## 🔮 0.3 — Trim as you play

- **Trim as you play.** Each key press and each world click out of combat trims one excess shard, and your keys and clicks work exactly as usual. On by default; switch either off in the window, or with `/mshards keys` and `/mshards clicks`.
  - Never trims in combat, while typing, with something on your cursor, or below your limit.
  - If the game blocks either option, it switches itself off and tells you.
- **Fast clicking can't trim too far anymore.** Spamming the button or macro used to dip below your limit, because bags update a moment after each delete. MaliShards now counts what it has just trimmed and stops exactly at your limit.
- **A new window in Mali Style.** Soulstone colors, your shard count front and center, a gauge that shows how far over your limit you are, arrow buttons for **Keep**, and switches for **Trim as you play**.
- **New icon** in the AddOns list, the window and on the minimap button, which now sits in the standard round minimap border.
- **New default limit: 16 shards.** Your own setting carries over if you've changed it.
- **The macro is made once.** It's created on your first login, as before. If you delete it, it stays deleted; **Create macro** or `/mshards macro` brings it back.
- `/mshards minimap` now hides or shows the icon right away, no `/reload` needed.
