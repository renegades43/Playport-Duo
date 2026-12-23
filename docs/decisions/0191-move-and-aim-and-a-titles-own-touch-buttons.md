# 0191: Move & aim, and a title's own touch buttons

**Status:** accepted, 2026-12-22, by the owner, who asked for BALL x PIT to play by touch with nothing
to set up first. Test build 8 played BALL x PIT on these controls on an iPhone Duo's inner screen;
the owner's recording of a run (2026-12-23) brought `aimAhead` below, not yet played. Amends
[0171](0171-on-screen-controls-input-mapping-and-gyro.md) (a fourth preset) and
[0074](0074-per-title-compatibility-defaults.md) (an entry may carry `layouts`).

## Context

BALL x PIT moves with W A S D and aims with the mouse. Gamepad, its starting layout, has the right
stick off, so it opened with no way to aim by touch. Point & click aims where the finger is but has no
stick, and its magnifier covers what is aimed at. A person could build the layout in the editor; a
player should not have to.

## Decision

- **Move & aim** is a preset beside Gamepad, Keyboard & mouse and Point & click: a floating W A S D
  stick over Point & click's pointer surface. The surface is always tap to click there, whatever the
  Trackpad switch was left on (that choice is kept), and shows no magnifier. Both follow from the
  layout chosen, so the saved format stays version 3.
- **A tap goes through a key stick** to a tap-to-click surface under it: up within `tapTime`, never
  `tapSlop` away, with no other finger aiming. A drag only moves. A pad stick keeps its double tap (L3, R3).
- **Its keys are drawn plain:** "Auto", not F over AUTO, and no letters in the stick.
- **A title may ship its own copy of a preset**, as `layouts` in its compatibility entry, in the form
  the layout editor saves and read by the same code. Drawn: the person's copy, else the title's, else
  the preset. The editor's Reset goes back to the title's. An unusable one fails PlayportKit's tests.
- **BALL x PIT** starts on Move & aim with pause (Esc), + and − (speed) and Auto (F), each held while
  the finger is: the game does Auto's toggling.
- **Its buttons keep 40 pt from the sides and 20 pt from the top.** The Duo's inner screen has no side
  safe area, so build 8's sat in its rounded corner and at its edge. Auto mirrors the stick.
  The four are one column, under the game's own speed icons and beside its progress bar: build 8's covered both.
- **In BALL x PIT a finger aims before it presses** (`aimAhead`, an optional number on a pointer surface;
  no other layout has it). A press moves the pointer and holds no button; the next press where that one
  was is the button, once. So an upgrade's stats show before it is taken. A press is up within a second
  without moving; a drag is an aim. Shooting is Auto's.
- **Under the character the aim goes up the field.** The game shoots only up its field, so a pointer
  under the character gave a flat shot to one side. From 0.91 of the picture's height, over the next
  0.04, the pointer leaves the finger for the middle height above it. The recording's 1,701 readings of
  the crosshair set the number: every one under the character was at 0.94 or lower down, and every
  deliberate shot at a low target beside it at 0.92 or higher up. A line at 0.70 would have moved two aims in five.
- **A touch's times are UIKit's own** (`UITouch.timestamp`). The three-finger tap may hold a lift back
  until it fails, and a late lift would make a short tap a long one.

## Costs

- Every menu button in BALL x PIT takes two taps, not only upgrades: Playport cannot tell a menu from play.
- With Auto off, aiming does not shoot. A press, then a second one held, does.
- A character standing high in the field, with the finger under it but above the strip, still shoots flat:
  Playport does not know where the character is.
- A quick tap of the left thumb that never becomes a drag clicks, and so aims, in the lower left.
- BALL x PIT's keys are from player guides, not from the game. + and − are the main keys
  (`0xBB`, `0xBD`); if the game wants the number pad's they are `0x6B` and `0x6D`.
- A tap's place, press and release go out together. A game that misses them needs the press held for a
  frame or two, which is not done without a game that shows it.
- An older build cannot read a game's record that names `moveAim`: it plays that game on its defaults
  and keeps the record as it was.
