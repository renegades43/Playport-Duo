# 0191: Move & aim, and a title's own touch buttons

**Status:** accepted, 2026-12-22, by the owner, who asked for BALL x PIT to play by touch with nothing
to set up first. Test build 8 played BALL x PIT on these controls on an iPhone Duo's inner screen;
the owner's recording of a run (2026-12-23) brought `aimAhead` below. Build 10 played it with a second
press to pick anything; the owner found that wrong for every menu, so a tap picks now (build 11, not yet played). Amends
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
  the finger is: the game does Auto's toggling. R beside Auto turns a building being placed (build 12;
  the owner had no way to). Player guides give R no other use.
- **Its buttons are whole at the right edge**, 12 pt in, by the owner's choice after build 10 had them 64 pt in.
  The Duo's inner screen has no side safe area, so pause starts 61 pt down, under the rounded corner that cut
  build 8's off. They may cover the game's own progress bar and speed icons at that edge.
- **In BALL x PIT a finger aims and only a tap presses** (`aimAhead`, an optional number on a pointer surface;
  no other layout has it). A finger moves the pointer and holds no button, so a hold shows an upgrade's stats
  and letting go takes nothing. A tap, up within 0.35 s without moving, presses the button there for 0.05 s.
  Playport cannot tell what has stats to show: the Build icon and the first building's card are at one
  place on the screen, so its place does not say either. Shooting is Auto's.
- **A finger's drag scrolls there:** a drag up or down moves the pointer and turns the wheel too, since Playport
  cannot tell a list from the field (build 13; the owner wants a list to move as on a phone). While a thumb
  steers it only aims. The game's lists follow the wheel (a player's post on its encyclopedia says so, and calls it
  slow); no guide gives the wheel a use in a fight. A second finger's drag turns it as well (build 12).
- **Under the character the aim goes up the field.** The game shoots only up its field, so a pointer
  under the character gave a flat shot to one side. From 0.91 of the picture's height, over the next
  0.04, the pointer leaves the finger for the middle height above it. The recording's 1,701 readings of
  the crosshair set the number: every one under the character was at 0.94 or lower down, and every
  deliberate shot at a low target beside it at 0.92 or higher up. A line at 0.70 would have moved two aims in five.
- **A touch's times are UIKit's own** (`UITouch.timestamp`). The three-finger tap may hold a lift back
  until it fails, and a late lift would make a short tap a long one.

## Costs

- A tap on an upgrade takes it at once: its stats need a hold.
- With Auto off, aiming does not shoot. A tap shoots once.
- A hold in the stick's zone, the lower left, shows nothing: it is the stick's.
- A character standing high in the field, with the finger under it but above the strip, still shoots flat:
  Playport does not know where the character is.
- A quick tap of the left thumb that never becomes a drag clicks, and so aims, in the lower left.
- BALL x PIT's keys are from player guides, not from the game. + and − are the main keys
  (`0xBB`, `0xBD`); if the game wants the number pad's they are `0x6B` and `0x6D`.
- A tap's place, press and release go out together. A game that misses them needs the press held for a
  frame or two, which is not done without a game that shows it.
- An older build cannot read a game's record that names `moveAim`: it plays that game on its defaults
  and keeps the record as it was.
