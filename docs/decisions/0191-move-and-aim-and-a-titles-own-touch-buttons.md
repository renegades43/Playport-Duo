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
- **BALL x PIT** starts on Move & aim with pause (Esc), − and + (speed; zoom in the base) and Auto (F), each held while
  the finger is: the game does Auto's toggling. R turns a building being placed; player guides give it no other use.
  It is 22 pt above Auto (build 14): beside it, the owner pressed it by accident. − is beside +, so all fit a 4.7-inch screen.
- **Its buttons are whole at the right edge**, 12 pt in, by the owner's choice after build 10 had them 64 pt in.
  The Duo's inner screen has no side safe area, so pause starts 61 pt down, under the rounded corner that cut
  build 8's off. They may cover the game's own progress bar and speed icons at that edge.
- **In BALL x PIT a finger aims and only a tap presses** (`aimAhead`, an optional number on a pointer surface;
  no other layout has it). A finger moves the pointer and holds no button, so a hold shows an upgrade's stats
  and letting go takes nothing. A tap, up within 0.35 s without moving, presses the button there for 0.05 s.
  Playport cannot tell what has stats to show: the Build icon and the first building's card are at one
  place on the screen, so its place does not say either. Shooting is Auto's.
- **A drag aims, a flick scrolls, two fingers zoom** (build 14). The game's wheel zooms its base and harvest (its own
  hints say so) and moves its lists. Build 13 turned it with every drag, so aiming a harvest zoomed. Now a finger that
  lifts within 0.35 s, 40 pt or more up or down from where it landed, turns it a notch a frame, twice as far as the finger
  went; a slower drag only aims. Two fingers turn it as they drag or pinch, and hold the pointer still. None of it while a thumb steers.
- **In a harvest a hold is the right button**, the game's "(hold) Speed Up" (build 14, the owner's ask). That button
  also dismantles buildings, so a hold must be sure.
  Playport cannot see the harvest; it follows the taps. A tap on the game's harvest button (`harvestButton`, its place in
  the picture, optional and only this title's), then one right of that column (the launch), starts it. A tap where
  the result's Cool button may be (`harvestDone`), any other tap in the column, Esc, or the in-game menu ends it; time
  does not, as a harvest's clock grows. A finger that has moved over 20 pt is a drag and never presses it.
- **Dismantle acts where the pointer was left** (build 16, the owner's ask). The game's card for a building gives the right
  button for it. A touch on the building leaves the pointer there, and the button clicks. The game asks first. It is
  16 pt or more from every other button. Mouse buttons now go up before keys in every layout.
- **No Move button** (build 17). Build 16 had one, Shift around a click; on the phone it did nothing, and the owner moved a
  building with the game's own four-arrow icon: tap it, the building, then the place. R turns the building.
- **Dismantle clicks only what was just touched** (`forSpot`, after a review). It clicks once as the finger lifts, still on
  the button and not one of three. A zoom, a flick, the stick, a new scene or a click before it means
  touching a building first; until then it is dim. In the base a finger always places the pointer where it is, whatever a harvest left behind.
- **R and Dismantle show only in the base** (the owner's ask). Nothing the game sends out says where it is, so
  Playport looks: the column of base buttons at the left of the picture is there in the base and nowhere else (`scene`, 6 by 24
  cells of brightness). About twice a second the frame's corner is compared with it. In 22 frames of
  the owner's recordings and screenshots the base scored 0.93 or higher and the harvest, Build menu and settings 0.33 or lower;
  the line is 0.75. Until the column was seen once since the start, and on a screen of another shape, they all show. A frame that cannot be read changes nothing until five in a row.
- **The launch goes where the aim was dragged.** After a drag or a hold, the tap that launches leaves the pointer. With neither, it aims too.
- **A finger of three picks nothing** until it lifts: three is the menu's tap, whose lifts now arrive before it is recognised.
- **The pointer waits for a press to end** before it follows the next finger: moved under the button, a click is a drag.
- **A lift is not held back in this layout** (`delaysTouchesEnded` off): the launch and the hold after it must come in order.
- **Under the character the aim goes up the field.** The game shoots only up its field, so a pointer
  under the character gave a flat shot to one side. From 0.91 of the picture's height, over the next
  0.04, the pointer leaves the finger for the middle height above it. The recording's 1,701 readings of
  the crosshair set the number: every one under the character was at 0.94 or lower down, and every
  deliberate shot at a low target beside it at 0.92 or higher up. A line at 0.70 would have moved two aims in five.
- **In a fight the lower half aims from below** (build 17, after the owner's recording of build 16). That number was right only
  for a character at the bottom: with it higher up, a finger behind it still gave a flat shot that flipped sides. The
  game turns any aim level with the character, or under it, into one about 12 degrees up. So in a fight a finger in the lower half puts the pointer
  high above itself, which aims up. A slide 110 pt sideways takes the pointer out to that side's edge and down, which is the
  flattest aim there is; turning back undoes it from where the finger is. A finger beside the field (the picture's middle half)
  is flat at once, and one near its sides part of the way. It blends in over 0.08 below the middle.
- **A fight is where the game draws its crosshair** (`CrosshairMark`). On a card, a hold must stay on what it shows, so Playport has to know.
  With the scene's reading it looks for the crosshair's ring where the pointer has rested: on at once, off at the second miss.
  In the recordings' fight frames the ring scored 0.93 or higher, and all else 0.66 or lower but
  Playport's own round buttons, which are not in the game's frame.
  A thumb on the stick counts as a fight too. With neither, the strip above is all there is.
- **A touch's times are UIKit's own** (`UITouch.timestamp`). The three-finger tap may hold a lift back
  until it fails, and a late lift would make a short tap a long one.

## Costs

- Aiming from below is untried on a phone. Aiming exactly level is not possible: the game's own limit is about 12 degrees up.
- Beside the character but inside the field, a finger in the lower half aims up until it slides: Playport does not know where the character is.
- Whether the crosshair stays on the upgrade cards is unknown. If it does, a hold on a card's lower half shows nothing.
- A tap in a fight's lower half takes the aim to the finger for its click, then back.
- On a screen that is not about the Duo's inner one's shape, R and Dismantle always show.
- The game's own mode for moving several buildings at once needs a drawn box, which a drag here does not do: it only aims.
- The harvest button's place is from the owner's screenshots of the Duo's inner screen. If the game moves it, or draws it
  elsewhere on another shape of screen, a hold does nothing: it fails safe, unless Rearrange moves onto that place.
- A harvest started without that button, or launched with a tap in the button column, has no hold to speed it up.
- A slow one-finger drag does not scroll a list: flick it, or use two fingers. A quick up or down flick in the base zooms.
- After a harvest its button is greyed out. A tap on it, then one beside it, still counts as a launch: a still hold is then
  the right button until the next tap in the column, unless Playport sees the base (`inBase`, build 16). After a drag between the two, that tap also clicks where the drag ended.
- A hold let go within 0.35 s where Cool would be ends the speeding up for that harvest.
- Cool's place is from one recording with one resource listed. The area leaves room for a longer list, unproven.
- A tap on an upgrade takes it at once: its stats need a hold.
- With Auto off, aiming does not shoot. A tap shoots once.
- A hold in the stick's zone, the lower left, shows nothing: it is the stick's.
- A quick tap of the left thumb that never becomes a drag clicks, and so aims, in the lower left.
- BALL x PIT's keys are from player guides, not from the game. + and − are the main keys
  (`0xBB`, `0xBD`); if the game wants the number pad's they are `0x6B` and `0x6D`.
- A tap's place, press and release go out together. A game that misses them needs the press held for a
  frame or two, which is not done without a game that shows it.
- An older build cannot read a game's record that names `moveAim`: it plays that game on its defaults
  and keeps the record as it was.
