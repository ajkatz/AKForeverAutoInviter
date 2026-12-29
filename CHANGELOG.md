# Changelog

## 0.4.3 (2026-12-29)

*Not yet checked in the game.*

- Someone who asks while still in another group is no longer lost. The game answers such an invite with
  "... is already in a group", and the addon used to log "invited" and leave it there. Now it tries again
  every 15 seconds for two minutes, so the invite goes out once they have left their group, and your chat
  says so. The game's line shows once; the retries' lines are kept out of your chat. If they ask again
  meanwhile, they are tried at once. After two minutes the addon gives up and says so.
  `/autoinv retry off` (or the box "retry if in a group") switches the retries off.
- An invite the game refused no longer counts as an invite: not for "each person once", not under a class
  cap, and the person may ask again at once.
- Recent now says when someone declined, and when the game found nobody by that name.
- Join requests: `/autoinv requests on` (or the box "accept join requests") accepts someone who picks
  Request Invite on your group, if your rules let them in - classes, class caps, levels, only guild or
  friends, the same as for a keyword. Anyone else keeps the game's Accept / Decline popup for you to answer;
  the addon never declines. Off unless you switch it on. Whether the game lets an addon answer that popup is
  not known yet: if it refuses, the addon says so once and leaves requests to you.

## 0.4.2 (2026-12-28)

*Not yet checked in the game.*

- Once per person: `/autoinv once on` (or the box "each person once" in the window, under the channels) invites
  the same person one time only. A keyword that also stands in somebody's advertisement no longer invites the
  advertiser every time the line comes round. It lasts for your play session - a `/reload` keeps it, logging in
  starts afresh. A whisper always invites, so someone whose invite ran out can whisper you again. Whoever
  joined your group is forgotten, so a member who dropped out is invited again when they ask. The first line
  turned away shows in Recent ("invited once already"); the same person's later lines are left out of it.
  `/autoinv once` lists who was invited this session, `/autoinv once clear` forgets them all,
  `/autoinv once clear First Last` one of them. Off unless you switch it on; a setup keeps it.

## 0.4.1 (2026-12-26)

*Not yet checked in the game.*

- Guild invites: a request in guild chat now brings up the line `/ginvite First Last`, ready to copy. Click
  the line, press Ctrl+C, then Enter, Ctrl+V, Enter - or type it yourself. The game refused every guild invite
  the addon sent by itself (from the guild chat line, and on a key press), and it refuses a button that runs
  `/ginvite` for you just the same ("A macro script has been blocked..."), so no invite ever went out. A
  `/ginvite` line you send from your own chat box is the one thing it accepts. The little x drops a request,
  one left alone for two minutes goes away, several wait their turn, and Shift-drag by the words around the
  line moves the box. It never takes your keyboard before you click the line.
- "auto invited: First Last" is now said in the guild chat only when the game itself says "You have invited
  ...". Before, no answer from the game within a few seconds counted as an invite - which is how the guild
  chat heard of invites that never went out.
- Keywords in other alphabets now work. A keyword like "порт" did not invite: the addon read the whispered
  line with tools made for English letters, which could cut a Cyrillic word's last letter in half, missed
  "Порт" and "ПОРТ", and never found the word inside a longer line. Keywords and "not with" words in Cyrillic,
  Greek and accented Latin letters now match whatever their case, as a whole line or - with "anywhere in a
  line" - as a whole word. If such a keyword still does not work after the update, type it in once more.
- Talk about an invite is no longer taken for a request: "raid invite is up" named a player "Is Up". Lines
  like "the invite was sent", "invite at 8" or "discord invite link" now name nobody.

- Guild invites: the answer in the guild chat ("auto invited: First Last" / "could not invite: ...") no longer
  draws "Interface action failed because of an AddOn" in a battleground or a boss fight. The client takes no
  chat from an addon while a match or a fight is on, key press or not; the addon now asks the client first,
  keeps the line in and says it on your first key press afterwards - or lets it go when it is two minutes old.
- A guild line the client refuses all the same is counted as failed, no longer as said.

## 0.4.0 (2026-12-07)

*New in this release and not yet checked in the game.*

- Exclusion words: `/autoinv exclude ironforge, IF` turns away a line that holds your keyword and one of these
  words - "LF enchanter" invites, "LF enchanter in Ironforge" does not. A word counts as a whole word, case
  aside; a word typed in CAPITALS counts only in capitals, so `IF` stops "in IF" and leaves "if you can" alone.
  `/autoinv exclude` lists them, `/autoinv exclude off` clears them; in the window it is the "not with" box
  under Keywords. A line turned away shows in Recent with the word, and a setup keeps the list.

## 0.3.0 (2026-11-30)

*New in this release and not yet checked in the game: channel picks, setups, and a guild invite sent on a key
press.*

- Only the channels you name: `/autoinv listen LookingForGroup` (or `lfg`, or the channel's number) hears that
  channel alone, more names add to it, `/autoinv listen world off` drops one and `/autoinv listen channel all`
  hears every channel again. Before, `listen` took only the word `channel` - every channel or none - and a
  channel's name was turned away. Also an "only these channels" box in the window.
- Guild invites from guild chat (`/autoinv ginv on`): anyone in guild or officer chat asking "can you invite
  First Last" gets that person a guild invite on your next key press - the game lets an addon send a guild
  invite only inside a key press or a click (tried at once, it was refused with a "blocked" error). The guild
  chat hears how it went - `auto invited: First Last`, `could not invite: First Last is in a guild`, or
  `- the game blocked it` - on a key press too (`/autoinv ginv say off` to keep quiet). An invite the game
  refuses is never reported as sent. Also a Guild box in the window.
- Setups: every rule saved under a name and loaded again in one go - `/autoinv setup save Raid night`,
  `/autoinv setup Raid night`, `/autoinv setup delete Raid night`, `/autoinv setup` to list; in the window a name
  box with Save and a button per setup (click loads, right-click deletes). Loading leaves on/off as it is.

## 0.2.0 (2026-10-23)

- Class caps: no more than N of each class (`/autoinv max 6`) and/or of one class (`/autoinv max druid 3`),
  also in the window beside each class. Your group is counted, you included, and so are invites still out.

## 0.1.0 (2026-10-23)

- First build: invite by keyword from whispers, guild, say/yell or public channels.
- Class list, level range, only guild members and/or friends, full party -> raid.
- A stranger's level by /who on your next key press; guild members' and friends' levels from the rosters.
- Party -> raid: when full, or any party you lead (`/autoinv raid always`).
- Raid assistant for everyone, or for a list of names (`/autoinv promote`).
- Settings window (`/autoinv`), recent decisions, `/autoinv log`, `/autoinv diag`.
