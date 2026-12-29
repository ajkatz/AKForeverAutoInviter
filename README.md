# AKForeverAutoInviter

Invites whoever says your keyword. For WoW: Forever.

`/autoinv` opens the window; `/autoinv on` starts inviting on this character (each character starts **off**).

## The rules

| Rule | Default | Command |
|---|---|---|
| Keywords | `inv`, `invite` - the whole line, case and punctuation aside | `/autoinv keywords inv, 123` |
| ... anywhere in a line | off (`can you inv me` does not count) | `/autoinv anywhere on` |
| ... but not with these words | none | `/autoinv exclude ironforge, IF`, `/autoinv exclude off` |
| ... each person once | off (every keyword line invites) | `/autoinv once on\|off`, `/autoinv once` (who was invited), `/autoinv once clear`, `/autoinv once clear First Last` |
| ... still in another group | tried again every 15 seconds for two minutes | `/autoinv retry on\|off` |
| Join requests (the game's Accept / Decline popup) | left to you | `/autoinv requests on\|off` |
| Heard in | whispers only | `/autoinv listen guild\|say\|channel\|whisper on\|off` |
| ... only some channels | every channel, once `channel` is on | `/autoinv listen LookingForGroup`, `/autoinv listen 4`, `/autoinv listen world off`, `/autoinv listen channel all` |
| Classes | every class | `/autoinv class rogue off`, `/autoinv class all` |
| Class caps | none | `/autoinv max 6` (no more than 6 of any class), `/autoinv max druid 3`, `/autoinv max druid off`, `/autoinv max off` |
| Level | any | `/autoinv level 10 20`, `/autoinv level 15` (15 and up), `/autoinv level 1` (any) |
| Only guild / friends | anyone | `/autoinv only guild\|friends\|both\|none` |
| Party -> raid | off | `/autoinv raid full` (only to invite a sixth), `/autoinv raid always` (any party you lead), `/autoinv raid off` |
| Raid assistant | nobody | `/autoinv promote all on`, or a list: `/autoinv promote add Name`, `promote remove Name`, `promote clear` |
| Guild invites asked for in guild chat (the `/ginvite` line, ready to copy) | off | `/autoinv ginv on`; the answer in the guild chat: `/autoinv ginv say on\|off` (on) |

Guild covers officer chat; say covers yell; `channel` is every numbered channel at once (General, Trade, LFG,
custom) - the word `channel`, not a channel's name.

Once per person (`/autoinv once on`): someone the addon has invited is not invited a second time by a guild,
say or channel line - made for a keyword that also stands in an advertisement repeated every few minutes. It
lasts for the play session (a `/reload` keeps it, a login starts afresh). A whisper always invites, and whoever
joined your group is forgotten, so a member who dropped out can ask again.

Someone who asks while still in another group: the game refuses the invite ("... is already in a group"). The
addon then tries again every 15 seconds for two minutes, keeps those repeated lines out of your chat, and tells
you when the invite went out or when it gave up. A refused invite counts for nothing - not as "once", not
under a class cap.

Join requests (`/autoinv requests on`): someone who picks Request Invite on your group is accepted if your
rules let them in - the same rules as for a keyword. Anyone else keeps the game's popup, for you to answer; the
addon never declines.

Exclusion words turn away a line that holds your keyword: with the keyword `lf enchanter` (and `anywhere` on)
and `/autoinv exclude ironforge, IF`, "LF enchanter for +15 agility" is invited and "LF enchanter in Ironforge"
is not. A word counts as a whole word, case aside - except a word typed in CAPITALS, which counts only in
capitals: `IF` stops "in IF" and leaves "if you can" alone (and misses "in if"). The window has them in the
"not with" box under Keywords; a line turned away is listed in Recent with the word that did it.

To hear only some channels, name them: `/autoinv listen LookingForGroup` (`lfg` for short) switches channels on
and hears that one alone; each further name is heard too. A number works - `/autoinv listen 4` - and is kept
as the channel's name, since the numbers differ between characters and the rules are shared. `/autoinv listen
world off` drops a pick (dropping the last one switches channels off rather than hearing them all), and
`/autoinv listen channel all` goes back to every channel. In the window it is the "only these channels" box
under Heard in: names or numbers, comma separated; empty means all.
The rules are shared by all your characters; on/off and the window's place are per character.

Class caps count everyone in your group - you too - and everyone invited in the last two minutes who has
not joined yet, so a rush of whispers cannot go past the cap. A class's own cap wins over "of each".

Raid assistants: only a raid has them, and only its leader hands them out. "Everyone" switches on the raid's
own everyone-is-assistant setting (and back off when you untick it); the list promotes each listed name as
they join, however they got there. Both, and `raid always`, work even when this character is not inviting.

## Setups

`/autoinv setup save Raid night` keeps every rule as it stands - keywords, where it listens, classes and caps,
levels, guild/friends, raid, assistants, guild invites - under that name; `/autoinv setup Raid night` (or a
click on its button in the window) puts them all back at once. `/autoinv setup` lists them, `/autoinv setup
delete <name>` (or a right-click on the button) drops one, and saving under a taken name replaces it. Setups
are shared by all your characters; loading one never switches inviting on or off.

## Guild invites from guild chat

With `/autoinv ginv on`, anyone in guild or officer chat who asks "can you invite First Last" (also
`ginv First Last`, `guild invite "First Last"`, "please invite my alt First Last to the guild") brings up a
small box with the line **/ginvite First Last** in it - if your rank may invite, and they are not on the
roster already. Click the line (it is picked whole), press Ctrl+C, then Enter, Ctrl+V, Enter: the line goes
out from your own chat box, and they get the invite. Typing the line yourself does the same. The box never
takes your keyboard before you click the line, the little x drops the request, a box left alone for two
minutes goes away, and several requests wait their turn in it. Shift-drag by the words around the line moves
it.

Why not one click? The game lets no addon send a guild invite - not from its own code, not from a macro, not
from a button that runs `/ginvite` for you (each was tried, and each drew the game's "blocked from an action
only available to the Blizzard UI" error). The one thing it accepts is a `/ginvite` line you send from the
chat box yourself. If the game ever refuses even that, a `/reload` clears it: some addons leave the chat box
in a state the game no longer trusts.

"invite me" and a bare "inv" name nobody and stay party requests; a line asking for someone else is never
one. Talk about an invite - "raid invite is up", "the invite was sent" - names nobody either.

The guild hears how it went - `auto invited: First Last`, or `could not invite: First Last is in a guild` (or
"already has a guild invite", "is not online", "is already in the guild"), from the server's own answer. An
addon may only chat inside a key press on this realm, so the line goes out on **your next key press** and is
dropped if none comes within two minutes. `/autoinv ginv say off` keeps the guild chat quiet.

## How a stranger's level is found

The client tells an addon a whisperer's **class** (from the whisper itself) but not their **level**. Guild
members and friends are looked up in the roster and the friends list, instantly. Anyone else needs a `/who`,
and this client allows a `/who` only on a key press - so the addon sends it on **your next key press**
(any key; the key still does what it always does). The answer is read from the chat and kept out of your
chat window. A request waits two minutes for a key press, so nobody is invited while you are AFK.

With every class allowed and no level range, nothing needs looking up: the invite goes out the moment the
line arrives.

## What it cannot do

An addon may not chat on its own on this realm - only inside one of your key presses, which is how the guild
invite answers go out - so it does not whisper back "sorry, wrong level". It says in
your own chat whom it invited, and why it skipped someone who whispered you. `/autoinv log` lists the last ten
decisions; the window shows the last six.

`/autoinv diag` writes a report into the saved file (`WTF\...\SavedVariables\AKForeverAutoInviter.lua`).
