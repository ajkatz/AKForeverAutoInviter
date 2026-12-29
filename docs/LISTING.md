# Listing text - AKForeverAutoInviter

**Summary (one line):** Invites whoever says your keyword - in a whisper, guild chat, say/yell or a public channel - limited to the classes and levels you pick, or to your guild and friends; makes the party a raid and hands out raid assistant if you like.

## Description

**Auto Inviter** - for WoW: Forever.

Say the word, get the invite. Set a keyword (`inv` and `invite` to start with), switch it on, and whoever
says it is invited - no clicking, no typing names.

- **Where it listens is up to you.** Whispers by default; guild and officer chat, say and yell, and the
  numbered channels (General, Trade, LFG, your own) each have a switch. The keyword counts on its own, or - if
  you like - anywhere in a line.
- **Words that say no.** "LF enchanter" gets the invite, "LF enchanter in Ironforge" does not:
  `/autoinv exclude ironforge, IF` turns away a keyword line holding either. A word in CAPITALS counts only in
  capitals, so `IF` never trips over "if".
- **Only the channels you name.** `/autoinv listen LookingForGroup` (or its number, `/autoinv listen 4`) hears
  that channel and no other; name more and they are heard too. Name none and the Channels switch hears them
  all.
- **Only the classes you want.** Untick a class and nobody of it is invited.
- **Class caps.** No more than six of any class, or no more than three druids - your group counts, you
  included, and so do invites still waiting for an answer.
- **Only the levels you want.** A range, or just a floor. Guild members and friends are checked on the spot;
  for anyone else the addon asks the server with a `/who` on your next key press (the game allows a `/who` only
  then), keeps its answer out of your chat, and invites them if they fit. Away from the keyboard? Nobody is
  invited behind your back - a request waits two minutes, then is let go.
- **Only your guild, your friends, or both.** Or anyone.
- **Still in another group?** The invite is tried again for two minutes, so it goes out once they have left -
  without them asking twice.
- **Join requests.** Switch it on and someone who picks Request Invite on your group is accepted when your
  rules let them in; anyone else keeps the game's popup for you.
- **Each person once.** Switch it on and nobody is invited a second time in a play session - no more invites
  to the advertiser whose line holds your keyword. A whisper always invites, and someone who joined and
  dropped out can ask again.
- **Raids.** Make a full party a raid when a sixth asks - or any party you lead, at once.
- **Raid assistant** for everyone, or just for the names on your list, however they joined.
- **Setups.** Save the rules as they are under a name - "Raid night", "Questing" - and load them again with one
  click in the window or `/autoinv setup <name>`.
- **Guild invites from guild chat.** "Can you invite First Last" in guild chat brings up the line
  `/ginvite First Last`, ready to copy: Ctrl+C, then Enter, Ctrl+V, Enter, and they get a guild invite from you
  (the game lets no addon and no macro send one) - with `auto invited: First Last` or `could not invite: First Last is in a guild` in the guild chat on your
  next key press.
- **Never in your way.** It invites only when you lead (or are on your own), skips whoever is already in your
  group, and tells you in your chat whom it invited - and why it passed on someone who whispered you.

Every setting is in one small window (`/autoinv`). The rules are shared by all your characters; each character
starts switched off.

## Commands

`/autoinv` opens the window.

- `/autoinv on`, `/autoinv off`, `/autoinv status`
- `/autoinv keywords inv, 123`, `/autoinv anywhere on|off`
- `/autoinv exclude ironforge, IF`, `/autoinv exclude off` - a keyword line holding one of these is turned away
- `/autoinv retry on|off` - keep trying someone who is still in another group (on)
- `/autoinv requests on|off` - accept join requests from whoever passes your rules (off)
- `/autoinv once on|off`, `/autoinv once`, `/autoinv once clear`, `/autoinv once clear First Last` - invite
  the same person one time only
- `/autoinv listen whisper|guild|say|channel on|off` - `channel` is every numbered channel at once
- `/autoinv listen LookingForGroup`, `/autoinv listen 4`, `/autoinv listen world off` - only the channels you
  name; `/autoinv listen channel all` hears every channel again
- `/autoinv class rogue off`, `/autoinv class all`
- `/autoinv max 6`, `/autoinv max druid 3`, `/autoinv max druid off`, `/autoinv max off`
- `/autoinv level 10 20`, `/autoinv level 15`, `/autoinv level 1`
- `/autoinv only guild|friends|both|none`
- `/autoinv raid full|always|off`
- `/autoinv promote all on|off`, `/autoinv promote add <name>`, `promote remove <name>`, `promote clear`
- `/autoinv ginv on|off`, `/autoinv ginv say on|off`
- `/autoinv setup`, `/autoinv setup save <name>`, `/autoinv setup <name>`, `/autoinv setup delete <name>`
- `/autoinv log`, `/autoinv diag`

## Community

Questions, bugs, ideas: the AK Addons Discord - https://discord.gg/cFvvvHVm4J - or the comments here.

Source: https://github.com/ajkatz/AKForeverAutoInviter
