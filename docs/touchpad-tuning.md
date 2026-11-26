# Touchpad tuning notes

This is the rationale behind the `bcm5974` curves installed by step
`45-xorg` and the Firefox scroll fix installed by step `70-desktop`. It
documents why the values look the way they do; the option table and live
commands are in [desktop.md](desktop.md).

## Stack and goal

The machine is a MacBookAir5,2 (11-inch, Mid-2012). Its trackpad is the
USB `bcm5974` device, driven by `libinput` and `xf86-input-libinput` on
Xfce/X11. The goal was to keep macOS-like pointer control: precise at
slow speeds, no runaway acceleration on fast flicks, and a two-finger
scroll that is usable for both text reading and quick page flings.

macOS uses its own velocity curve and compositor-level momentum. X11 and
libinput do not provide inertial scrolling, so the achievable target here
is a bounded, smooth acceleration curve plus XInput2 pixel scrolling in
clients that support it.

## Device scale

`bcm5974` does not report an ABS resolution. libinput infers one from the
Apple touchpad size hint in its udev quirks: the touch range is 9648 x 4462
over 104 x 75 mm, which gives about:

- X: 92.77 units/mm
- Y: 59.49 units/mm

libinput normalizes pointer motion to 1000 dpi internally (39.37 units/mm).
For the custom pointer filter the input speed `x` is in raw `bcm5974`
units/ms while the output `y` is in 1000-dpi units. The physical gain is
therefore:

```
gain = (y / x) * (92.77 / 39.37) = (y / x) * 2.356
```

That is why the stored `AccelPointsMotion` values are numerically smaller
than the physical gains they produce.

Scroll is different. The custom scroll filter receives and returns raw
`bcm5974` units, so its gain is simply `y / x`; no 2.356 factor applies.
Getting this wrong makes scrolling roughly 2.36x slower than intended,
which shows up as a laggy start.

## Pointer curve

The custom profile replaces libinput's adaptive touchpad filter, which had
a low-speed gain around 0.14x, a plateau around 0.4x, and a fast-flick gain
above 2x. The installed 22-point curve uses step `2.0` raw units/ms
(about 21.6 mm/s per point) and is designed so that:

- slow movement stays around 0.25x gain;
- gain rises smoothly through the mid range;
- fast movement is capped at about 1.06x.

The slow points were kept stable across tuning passes because the preferred
feel was "slow is precise", not "slow is fast". The cap is the important
part: without it, a fast flick produces a large, hard-to-control jump.

## Scroll curve

Switching the pointer profile to custom also bypasses libinput's adaptive
scroll filter. With no custom scroll points, libinput falls back to a 1:1
scroll filter, which is about 3.7x faster than the old adaptive 0.267x
constant and feels unusable.

The installed 48-point scroll curve uses step `1.0` raw units/ms (about
10.8 mm/s per point):

- around 0.25x gain at slow speeds, close to the old adaptive scroll gain;
- a smooth ramp through the middle;
- about 0.9x at a full fling, capped by the last segment.

`ScrollPixelDistance` stays at `20`. Lowering it makes scrolling faster and
was rejected during tuning. The value is applied by the X driver after the
libinput filter; it is a separate knob from the curve.

A small start lag remains. libinput's gesture detector requires about
1-1.5 mm of finger movement (and up to 150 ms) before it commits to a
two-finger scroll; the first wheel click then adds more movement. There is
no libinput option for this threshold, so it is a stack limitation rather
than a curve problem.

## Firefox pixel scrolling

Firefox's `general.smoothScroll` default is already `true`; it is not the
missing piece on X11. Firefox only consumes XInput2 scroll valuators when
`MOZ_USE_XINPUT2=1` is present in its environment. Without it, libinput's
fine-grained deltas are delivered to the page as legacy wheel clicks of
about three lines each.

Step `70-desktop` installs a user-level
`~/.local/share/applications/firefox.desktop` override derived from the
system entry, changing every `Exec=firefox` line to
`Exec=env MOZ_USE_XINPUT2=1 firefox`. Menu and dock launches then use pixel
scrolling. A terminal launch needs the variable explicitly:

```bash
MOZ_USE_XINPUT2=1 firefox
```

Restart Firefox after the step; the override takes effect on the next
launch.

Applications that still use legacy wheel events will still scroll in
discrete clicks. That is X11 wheel quantization, not the acceleration
curve; XI2-aware clients avoid it.

## Applying and persisting

The live session can be tuned with `xinput`, but the persistent settings
are the Xorg drop-in. After changing the repo:

```bash
sudo ./install.sh --apply --only touchpad
```

Then log out and back in so the X server rereads
`/etc/X11/xorg.conf.d/40-mba12-touchpad.conf`. Step `70-desktop` installs
the Firefox override; `--only xorg,desktop` runs both steps.

The verification script checks for the custom pointer and scroll options
and for the Firefox launcher override.

## Known limits

- No momentum/inertial scrolling: libinput has no such feature and X11 has
  no compositor-level scroll animation for wheel clients.
- No three-finger drag on this stack.
- X11 wheel-click quantization remains for clients that do not use XI2.
- The libinput gesture start threshold is not configurable.
- The Apple touch-size quirk already provides touch-size palm rejection;
  no extra palm option is needed.
