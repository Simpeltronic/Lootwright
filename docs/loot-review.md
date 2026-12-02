# Reviewing shared loot (form shares)

Players paste their `/if share` text into a Google Form. Nothing counts until **you** approve it.
Think of it as an inbox: rows arrive unchecked, you check them, only checked rows go into the data.

## Setup (done 24 Nov 2026)

- Form "Share Lootwright loot data" (file "Lootwright loot shares" in your Google Drive): one required paragraph question, no email collection, no sign-in.
- Player link (in `Loot.lua` `SHARE_URL`): https://docs.google.com/forms/d/e/1FAIpQLSdIGto84x7yXrYVuymZ4tesnzN8PcrUmV0tHfGXat3XFk770A/viewform
- Answers go to the sheet "Untitled form (Responses)" (Drive, private). Columns: Timestamp, Paste your share text, Nickname for the thank-you list (optional, added 27 Nov 2026), **OK** (yours).

## Each time you want new shares in (about once per release)

1. Open the sheet. For each new row (empty OK cell), look at the share text:
   - It starts with `!LW:1!` and ends with `!End:LW!`.
   - It's not huge for one player (hundreds of mob kinds with thousands of corpses each is suspicious).
   - The same share ID repeated is fine: the latest approved one wins.
2. Looks fine? Type **x** in the OK column of that row (only a plain `x` counts). Looks fake or odd? Leave it empty; anything other than `x` stays waiting.
3. File > Download > **Comma-separated values (.csv)**. Save it as `tools/data/form_shares.csv` and **replace the old file**. The download always holds every row (old and new, with your earlier `x` marks), and the merge rebuilds the totals from scratch each time, so never add rows by hand.
4. Run `python -I tools/merge_loot.py`. It prints:
   - the approved totals (corpses, mob kinds with 20+ corpses),
   - **"N form rows wait for your review"** with, per row: share ID, build, mob kinds, corpses, and whether it updates an approved share. Anything listed there is NOT counted yet.
5. `python -I tools/release.py` does steps 4 and the rest of the build.

## Good to know

- **Rows without an `x`** are never counted. The merge lists them as waiting.
- **The same player sharing again:** their new row replaces their older one (same share ID). Approve the newer row with an `x`.
- **GitHub shares** still come in through `gh` automatically. Only the form sheet needs the CSV step.
- **Old addon versions are rejected:** a new share from an addon older than 0.16.0 may include loot counted while in a group (that version pauses counting in groups), which makes rates too high, so `merge_loot.py` does not merge it, even if you approve it. From 0.16.0 the addon keeps counts from before that apart and shares only newer ones, so a 0.16.0+ share is clean. Shares approved before 0.16.0 stay: their exact text is listed in `tools/grandfathered_shares.txt` (don't add new ones). The review list marks such rows, and the merge prints the rejected ones at the end. The player has to update and share again. Before 0.16.0 even an updated player's share held their old counts, so the version only said when they last shared.
- **Nicknames:** the form (and the GitHub form) has an optional "Nickname for the thank-you list" field. The merge writes the nicknames of approved players to `CONTRIBUTORS.md` (only letters, digits, spaces and _ . -, at most 24 characters; the latest approved share decides). Commit that file after a merge. A rude or impersonating nickname? Leave the row unapproved, or ask the player to share again with another name.
- **One row = one player.** If a row holds several share blocks, only the last counts, and the merge warns about it.

## Rules the data still has to pass (nothing to do by hand)

- A mob needs 20+ corpses from 2+ different contributors, and none over 75% of the corpses.
- An account (here: share ID) whose 95% range for some item doesn't overlap the others' gets dropped.

## Weak spot to know about

A form has no accounts, so one person could submit under many share IDs and look like several players.
The check above is you: don't approve several near-identical shares that arrive together.
Shares from GitHub issues still use the stricter `loot-ok` label process and work next to this one.
