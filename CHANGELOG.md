# Gamepad Camera Offset

## Unreleased

- Options > AddOns: the settings page is now under Gamepad, with our other gamepad addons, so the list stays short
- The side offset goes four times as far: 100% is now 12 yards (it was 3). Your saved side offset is converted, so your camera stays where it was
- Keep character on screen (off until you turn it on): lowers the side offset while you're zoomed in, so your character stays on screen; zoom back out and it comes back
- The side slider moves in 2% steps (it was 5%), for finer control near the center

## 1.3.0

- The chat command is now /gpco (or /gamepadcameraoffset); /gco no longer works
- Stop at center: a held Left or Right key (or the D-pad during hold & drag) stops at the center too; press again to go past it
- Stop at center: the left stick stops at the center until you let it go; push again to go past it

## 1.2.1

- Tidier code behind the scenes: nothing changes in game

## 1.2.0

- Hold & drag works on a controller: bind it to the right stick's click, then move the side offset with the left stick or the D-pad
- While it's held, the left stick moves the camera, not your character; in a fight, the D-pad's left and right step it instead
- A Drag speed slider: how fast hold & drag moves the side offset, with the mouse or the left stick
- Stop at center (off until you turn it on): hold & drag stops at the center for a moment, with a short buzz on the controller, so you know it's centered
- A Step size slider (20% until you change it): how far a Left or Right key, or the D-pad while hold & drag is held, moves the side offset

## 1.1.0

- Keys for the side offset, in Key Bindings > AddOns:
  - Hold one (a mouse button too, like the middle one) and move the mouse left or right
  - Or step it left and right; held, it keeps going (works on a controller)
- None is bound until you bind it
- A Key Bindings button on the settings page opens them

Thanks to stozeel on CurseForge for suggesting it: an excellent idea.

## 1.0.1

- New icon: a tauren with horns, hair and a cape, seen from behind

## 1.0.0

First release.

- Side offset: the camera over your right or left shoulder
- Tilt: your character sits lower on the screen, so you see more ahead
- Tilt when looking down: how much of the tilt stays when you look down
- Works on a controller and with keyboard and mouse
- Every setting starts at the game's own value: nothing changes until you move one
- Settings in Options > AddOns > Gamepad Camera Offset, or /gco
