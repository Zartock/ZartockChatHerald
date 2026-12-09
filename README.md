# Zartock Chat Herald

Keeps guild chat, whispers and the words you care about from drowning in
everything else that goes on in chat.

## Features

**Guild tab with an unread counter**

- Makes a "Guild" chat tab for each character the first time they log in
  while in a guild. It shows guild chat, officer chat and guild achievements.
- While you are looking at another tab, a green bubble on the Guild tab counts
  the new messages. It stays visible when the chat tabs fade out.
- The bubble turns red and pulses when one of those messages has one of your
  keywords in it.
- Guild chat stays in your main tab as well. Type `/zch guildmain` to take it
  out of there.
- All chat tabs stay fully visible instead of fading out when the mouse is
  away from the chat. Type `/zch tabs` to get the fading back.

**Keyword alerts**

- Add words in the settings window (`/zch`) or with `/zch add <word>`. When
  someone uses one, a notice pops up near the top of the screen telling you
  who said it and where, and a sound plays.
- Each word has its own chats to watch: guild, party, raid, say/yell, General,
  Trade, LookingForGroup and other channels. New words start with guild,
  party and raid. Click a word in the settings window to change its chats.
- Your character's name counts as a keyword, unless you turn that off. It
  has its own chats too (guild, party, raid and say to start with).
- Keywords are coloured in the chat window, so they are easy to find.
- Words match whole words, ignoring case (also for Å, Ä and Ö): `mount` does not match "mountain".
  A `*` at either end stands for the rest of the word:
  `heal*` matches "healer" and "healing", `*heal` matches "overheal", and
  `*heal*` matches any word containing "heal", such as "unhealthy".
- Click a guild alert to jump to the Guild tab.

**Whisper window**

- Whispers and Battle.net messages go to a window of their own, with a list of
  conversations on the left and a reply box at the bottom.
- When a whisper arrives, or you whisper someone from the normal chat box, the
  window opens on that conversation. It does not take the keyboard, so you can
  keep moving. In combat it waits until the
  fight is over (`/zch combat` changes that).
- While the window is closed and you have unread whispers, an envelope button
  with a counter shows on screen. Click it to open the window.
- Each conversation keeps its last 200 lines between sessions, per character.
- Right-click a name (in the conversation, the list or at the top) for the
  same menu you get in normal chat: invite, add friend, ignore, report and so on.
- Shift-click items into the reply box as you would in normal chat.
- Whispers you send from the normal chat box show up in the window too.
- The window can be moved and resized. Esc closes it.

The game's taskbar icon flashes for whispers and keyword alerts when the game
is in the background.

## Settings

Type `/zch` to open the settings window. There you can add and remove
keywords and turn each feature on or off. Everything in it can also be set
with the commands below.

## Commands

| Command              | What it does                                                    |
| -------------------- | --------------------------------------------------------------- |
| `/zch`               | Opens the settings window.                                      |
| `/zch help`          | Lists the commands and your current settings.                   |
| `/zch w`             | Opens or closes the whisper window. Can be bound to a key too.  |
| `/zch add <word>`    | Alerts you when `<word>` comes up in chat.                      |
| `/zch remove <word>` | Stops alerting for `<word>`.                                    |
| `/zch keywords`      | Lists your keywords.                                            |
| `/zch name`          | Turns alerts for your own name on or off.                       |
| `/zch highlight`     | Turns colouring keywords in chat on or off.                     |
| `/zch sound`         | Turns the sound for keyword alerts on or off.                   |
| `/zch guildtab`      | Makes the Guild tab, or puts its settings back if changed.      |
| `/zch guildmain`     | Shows or hides guild chat in the main chat tab.                 |
| `/zch badge`         | Turns the unread counter on the Guild tab on or off.            |
| `/zch tabs`          | Keeps all chat tabs fully visible, or lets them fade again.     |
| `/zch popup`         | Turns opening the whisper window for new whispers on or off.    |
| `/zch combat`        | Lets the whisper window open in combat as well.                 |
| `/zch hide`          | Hides whispers from the normal chat, so they are only in the window. |
| `/zch button`        | Always shows the envelope button, not only for unread whispers. |
| `/zch flash`         | Turns flashing the taskbar icon on or off.                      |
| `/zch move`          | Unlocks the keyword alerts so you can drag them somewhere else. |
| `/zch reset`         | Puts the window, button and alerts back where they started.     |
| `/zch test`          | Shows a test alert, guild messages and a test whisper.          |

To bind a key to the whisper window, look for "Zartock Chat Herald" under
Key Bindings, AddOns.

## Good to know

Use either this addon or WIM, not both: with both turned on, every whisper
opens two windows.

During some boss fights the game hides chat from addons. Whispers that arrive
then are added to the window once the fight is over, and are never hidden from
the normal chat. Keyword alerts do not work for messages sent during that time.

## Feedback

Found a bug or have a suggestion? Please open an issue on the project's
GitHub page.
