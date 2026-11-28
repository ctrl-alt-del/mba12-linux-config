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

libinput normalizes the built-in pointer filters to 1000 dpi internally
(39.37 units/mm). The custom filter bypasses that normalization: both its
input and output are in raw `bcm5974` units. Because the X server consumes
the output as 1000-dpi pixels, the cursor gain relative to the old
normalized filter is:

```
gain = (y / x) * (92.77 / 39.37) = (y / x) * 2.356
```

So the stored `AccelPointsMotion` y values are numerically 2.356x smaller
than the equivalent normalized gains. Scroll is the same: the custom
scroll filter uses raw `bcm5974` units. The old adaptive scroll gain of
0.267x was applied to normalized units, which is only about 0.113x in
raw `bcm5974` units. Treating 0.267x as a raw gain makes scrolling 2.36x
too fast.

## Pointer curve

The custom profile replaces libinput's adaptive touchpad filter, which had
a low-speed gain around 0.14x, a plateau around 0.4x, and a fast-flick gain
above 2x. The installed 22-point curve uses step `2.0` raw units/ms
(about 21.6 mm/s per point) and is designed so that:

- slow movement stays around 0.25x effective gain;
- gain rises smoothly through the mid range;
- fast movement is capped at about 0.90x.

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

- around 0.11x gain at slow speeds, matching the old adaptive scroll
  output in raw units;
- a smooth ramp through the middle;
- about 0.25x at a full fling, capped by the last segment.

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

### Session restore

The desktop entry does not cover Firefox started by Xfce session restore.
After a crash or an unexpected shutdown, `xfce4-session` re-runs its saved
command (`/usr/bin/firefox ...`) directly, so the process never sees the
`Exec=env` line. Step `60-dotfiles` links `dotfiles/.xsessionrc` to
`~/.xsessionrc`, which exports `MOZ_USE_XINPUT2=1` for the whole X session.
`/etc/X11/Xsession` sources that file before starting `xfce4-session`, so
the restored browser inherits the variable. Log out and back in once after
installing it; an already-running session is unaffected.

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
