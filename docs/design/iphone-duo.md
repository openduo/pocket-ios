# 多多随身 on iPhone Duo

How the app lays out on the foldable. Every other iPhone keeps the phone layout and stays portrait.

The layout follows the size classes, the window size and the fold the system reserves, never the
device model (`DuoLayout.choose` in PocketCore, `ConversationView`). Only a foldable allows landscape
(`Foldable`, `AppDelegate`). The app tells from the screen's shape at launch: both displays are far
squarer than any iPhone that does not fold. Knowing it from the first frame matters because a window
that starts portrait and turns later stays portrait, drawn a quarter turn off, under anything
presented before the turn (the call view, a sheet). A hinge update also marks the device foldable,
for a foldable whose screens the shape check does not recognise.

## Two uses

**Open flat, in the hand**, it is read and typed on, so it works like a chat app: a list, and one
conversation. **Standing up** (the tent, or half-folded on a table) it is looked at from across the
room, so it is a display: the big mark and large type.

## Layouts

| Posture | Layout | What it shows |
|---|---|---|
| Closed, upright (and every iPhone) | `phone` | one conversation; the list is a drawer from the left; an opened session is pushed, ‹ goes back to 多多; ambient mode has its call view and pill |
| Inner display, portrait, flat | `full` | the same screen as `phone`, with the room's strip in place of the call view and the pill |
| Inner display, landscape, flat or as a book | `side` | the list on the left; the conversation picked in it on the right |
| Outer display in landscape (tent, or held sideways) | `tent` | the big room with its round controls (静音 · 别说了 · 关闭, or 开环境模式, and 对话, which opens the thread in a sheet) |
| Half-folded on a table | `tabletop` | the upright half only displays the room; one row of round controls (会话, 静音, 别说了, 关闭) and 多多 below. A session rises from the bottom over the lower half; 回到多多 or pulling down closes it |

The open session belongs to the app, not to a layout: folding and turning keep it, and the
half-written notification (kept per session) and 多多's draft with it. The tent shows the room
whatever is open.

Without the scope to see sessions there is no list, and `side` gives 多多 the whole width.

In `tabletop` a hairline (the composer's) marks the fold under the room's controls, and the
conversation scrolls out under it with the system's soft scroll edge, so no row looks cut.

## The list

One list, the same in the drawer and beside the conversation:

- 多多 first, with what it is doing or its last answer; the name is bold when it answered while
  another session was being read.
- Then every other session, the running ones first, then by latest activity. That order is set when
  the list comes up or the app returns to the front. While the list is on screen the rows keep
  their places and only their text changes; a new session goes first. The second line says
  where it lives (飞书, 任务) and the tool in use; the right side says 正在运行 or when it was last
  active. The dot repeats 正在运行 and never says anything alone: colour is not a signal by itself.
- A bold name means activity since the session was last opened on this phone (`SeenSessions`). The
  first list a phone gets is the starting point, so nothing is bold at first.
- The channel's list has no message text, so the rows do not preview other sessions.

In `side` the grip on the line between the list and the conversation switches between three fixed
widths, up to half (`ListWidth`), and past the narrowest puts the list away. There is nothing in
between and no animation: each width wraps the whole conversation again. The button at the top left puts it away
too, and stays at that place to bring it back. Both choices are remembered. As a book the list
always shows: the system gives each side its half.

In `side` the list also carries the Passport and settings at its top, and it is watched for as long
as it shows (docs/ble-protocol.md).

## Another session

It has the same place, title row and input as 多多, and is still not mistaken for it: the input has
a bell, a brown border and 「通知 main…」, because sending puts a notification into that session. A
refusal shows above the input and keeps the text. A session that takes none says so there.

A message in a group chat is on the left under its writer's name, with what it answers cut to one
line; what the channel added for the agent is folded under it. A tap opens either.

A notification in a session is written for the agent, so it is one line, like the steps: a bell,
the sender and how it starts. A tap opens the text. A tap on the conversation, or a scroll into the
keyboard, puts the keyboard away; another session puts it away at once, without its animation.

A long session opens with its latest rows (`ThreadTail.page`); 「更早的 N 条」 at the top adds more and
keeps the reader at the same row.

## The room

- **The strip** (`RoomStrip`), over 多多's conversation open flat: the small mark, the state, and 静音,
  别说了 and 关闭 while ambient is on (在这台手机上听 or 重新打开 when it needs that). It does not
  repeat the answer, which is right below. In `side` it is always there and names 多多 while ambient
  is off; in `full` the navigation bar does that.
- **The big room** (`BigRoom`), standing up: the animated mark (`LogoMark`), the state under it, and
  in large type what is being said, the current tool step, or the last answer with its question
  (`LastExchange`). In the tent, attachments waiting in the composer turn 对话 into 「1 个待发」, and
  something shared into the app opens the thread.

Where a layout draws the room, ambient mode opens no full-screen call view and the pill is hidden;
the ambient button toggles it.

## The vertical bar

Where the system places its vertical bar at the trailing edge (the closed outer display, and the
inner display in landscape), every bar item goes into it (`axisBehavior(.verticalPreferred)`) and
the top keeps no title band. Closed: the live mark in place of 多多's title, the list, settings, the
Passport and the ambient button. Beside the list only the ambient button is left. The bar's
presence is the `verticalBarEdge` trait, not the device model.

## Keyboard

The keyboard lifts the composer as usual: 多多 is at the bottom in every layout that types.

## Not in this round

- A hint to the brain that the reply will be read on a large display (tent, tabletop).
- Keeping the screen on in the tent or on the table: it follows the existing 保持屏幕常亮 setting.

## Prototype

A prototype with fixture data (not published) was used to choose these layouts in the iOS 27.1
iPhone Duo simulator. To see the real app in each posture:
`-PocketDemo sessions` (DEBUG) shows ambient speaking with a session list and rows.
