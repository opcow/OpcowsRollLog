# Opcow's Roll Log

Logs group loot rolls: who chose need, greed, disenchant or pass on each item, what they rolled and
who won. It reads the loot lines in chat, using the game's own wording.

## The log

A tab docks to a screen edge, the middle of the left edge at first. Click it to open or close the
log. The tab counts the items you haven't seen yet.

- One item per page. Flip through the pages with the arrows. The last 20 items are kept (5 to 50
  in the settings).
- Players are listed under Need, Greed, Disenchant, Pass and, while the roll is still going,
  Waiting: group members who haven't chosen yet. Names are in class colours.
- Drag the grip on the panel's loose side to make the log longer or shorter. Scroll with the wheel
  or the scroll bar when the list is longer than the log.

## Moving it

Drag the tab. Dropped near a screen edge it docks there; dropped anywhere else it stays put and
opens the way of the last edge it was docked to. Shift-click the tab to lock it.

## Settings

The gear on the panel opens the settings: scale (50 to 200%), how many items to keep, lock, and
Clear (click twice).

## Commands

- `/orl`: opens or closes the log
- `/orl lock`, `/orl unlock`
- `/orl test`: a test roll
- `/orl sim`: five made-up items, to see the pages
- `/orl debug`: prints loot lines the log couldn't read, until a reload
- `/orl clear`: empties the log
- `/orl reset`: the tab back in the middle of the left edge, the log back to its first length

The log is saved per character.
