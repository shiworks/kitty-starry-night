# kitty-starry-night

[日本語はこちら](README.ja.md)

![kitty-starry-night demo](assets/demo.gif)

A night-sky screensaver that lives *behind* your text in the [kitty](https://sw.kovidgoyal.net/kitty/) terminal.
Stars twinkle on, a skyline grows window by window, a shooting star crosses the sky, and after a while
everything fades out and starts over. Serves no purpose but to entertain.

It is one file, written in Slang, and uses only kitty's custom shader feature. No browser, no extra program.
Your text is never touched: the shader only draws on pixels that still show the plain background.

> Inspired by the "Starry Night" module of After Dark. This is a from-scratch work: it contains no code or
> artwork from the original or from any other implementation. It is not affiliated with or endorsed by the
> makers of After Dark.

## Requirements

- kitty **0.49** or newer (custom shaders written in Slang)
- Shell integration, only if you want the "command finished" shooting star (it works without it)

## Install

1. Copy `starry-night.slang` to `shaders/starry-night.slang` in your kitty config directory
   (usually `~/.config/kitty/shaders/`).
2. Add this line to `kitty.conf`:

   ```
   custom_shaders starry-night
   ```
3. Reload the config (`ctrl+shift+f5` by default) or restart kitty.

That is all you need. Two more files are optional:

- **A click star that flashes at the moment of the click.** Copy `click-star.slang` and
  `starry-night.pipeline` to the same `shaders` folder and use
  `custom_shaders starry-night.pipeline` instead. (With the plain shader the star flashes every
  5 seconds, because a single shader cannot know when the click happened.)
- **The season chosen by the date.** Copy `gen-season.py` next to `kitty.conf`, make it executable and
  put `geninclude gen-season.py` in `kitty.conf` *instead of* a `custom_shaders` line. It uses the
  click star above as well. The season is picked when kitty starts or the config is reloaded.

A translucent window (`background_opacity` below 1) works, but dim dots are harder to see against a busy
wallpaper. The shader makes lit pixels opaque to help.

## Settings

Everything you will want to change is in the **SETTINGS** block at the top of `starry-night.slang`.
Edit the numbers, save, and kitty picks the change up on reload.

| Setting | What it does |
|---|---|
| `BRIGHTNESS` | Overall brightness. Lower it if it distracts you. |
| `PIXEL_SCALE` | Size of one scene "pixel". `0` picks one from the window height. |
| `PALETTE` | `0` Original, `1` Windows, `2` Amber, `3` Green, `4` Neon |
| `SEASON` | See below. |
| `SCENE` | Where the night is seen from: `0` city, `2` sea (more are planned). See below. |
| `SHOW_MOON`, `SHOW_SHOOTING_STAR`, `SHOW_PLANE`, `SHOW_AURORA`, `SHOW_RAIN`, `SHOW_THUNDER`, `SHOW_FIREWORKS`, `SHOW_FLASHER`, `SHOW_WHALE` | `true` / `false` for each thing in the sky (the flasher is the red light on a rooftop, or the lighthouse at sea; the whale only appears at sea) |
| `COMMAND_STAR` | A shooting star when a command finishes (needs shell integration; every command counts) |
| `CLICK_STAR` | A star where you last clicked the left mouse button. It goes out with the stars at the end of each round |
| `MOON_PHASE` | `0` new moon, `1` full moon, `-1` a different phase every round |

Timing, sizes and colors live in the "Tunables" section right below, including the heights at which
things fly (`SANTA_Y_MIN`, `FIREWORK_Y_MAX` and so on). To see everything quickly, see
[DEVELOPING.md](DEVELOPING.md).

### Seasons

`SEASON` adds one more layer on top of the night sky:

| Value | Season | What you get |
|---|---|---|
| 0 | none | |
| 1 | Christmas | A sleigh with two reindeer (the front one has a red nose) crosses the sky |
| 2 | New Year | Fireworks go up all the time, a few at once |
| 3 | Valentine | Something comes in from the sky and draws a glowing heart |
| 4 | Tanabata | The Milky Way, shimmering and twinkling. Orihime (pink) and Hikoboshi (cyan) drift toward each other over a round, a bridge of light is laid between them, and just before the round ends they meet |
| 5 | Tsukimi | A huge harvest moon with the rabbit pounding mochi, and swaying pampas grass at the edges |
| 6 | Sakura | Tiny pink flowers drift down, and blossoming branches reach into the top corners |
| 7 | Halloween | Bats, a witch on her broom, and a vampire |
| 8 | Summer | A fireworks festival with a finale and big shells, and a meteor shower whose meteors are marked with small plus signs and crosses |

The shader cannot see the date, so the season is chosen by hand, or by date with `gen-season.py` (see above):
Christmas Dec 1–25, New Year Dec 26–Jan 7, Valentine Feb 1–14, Tanabata Jul 1–7, Summer Jul 8–Aug 31,
Tsukimi Sep 10–Oct 10, Halloween Oct 20–31, Sakura Mar 20–Apr 15.

### Scenes

`SCENE` is a separate choice from the season: it decides where you are looking from.

| Value | Scene | What you get |
|---|---|---|
| 0 | City | A skyline that lights up window by window, with a red light blinking on one roof |
| 2 | Sea | Water that mirrors the stars, the moon's path, fireworks and hearts. Lights on a far shore, a lighthouse with a turning beam, passing ships, and now and then a blue whale far out (very rarely it leaps) |

More scenes are planned. With `gen-season.py` you can pick one for a test with `STARRY_SCENE=2 kitty`.

### The sky

- **Every round** opens in the dark. A big meteor crosses the empty sky, then the stars begin to twinkle on a few at a time,
  and only then do the windows light up, from the ground up. At the end everything that comes and goes in the sky leaves first,
  then the lights go out.
- **The moon** climbs out from behind the skyline once the skyline is built, from the left or the right, and sets again
  at the end. It washes out the stars around it, more so the fuller it is, and the Milky Way too.
- **Rain** turns the sky overcast: the moon is nearly hidden, the stars thin out, and everything high up
  (aurora, shooting stars, fireworks, aeroplanes, the sleigh) is gone. With `SHOW_THUNDER` the sky now and
  then flashes softly behind the clouds while it rains. No bolt is drawn.
- **The aurora** is pale and slow, red at the top, and leaves before the stars go out at the end of a round. It never
  shows up while it rains.

## How it works

The picture is a pure function of the pixel position and the time. It keeps no state between frames:
every star, window and shooting star is derived from an integer hash of its cell and of the "cycle" it is
currently in. That is why it can run forever without drifting, and why a round can fade out and restart
cleanly.

kitty tells a shader where the last click was, but not when. So with the plain shader the click star flashes every 5 seconds instead, and if you do not click again it comes back with the next round. With `starry-night.pipeline`, kitty itself starts a short animation at each click, and the star flashes once and fades out.

## Contributing

I am sharing this as it is. **Issues are not monitored and pull requests may go unanswered.**
Please fork it and make it yours.

## Thanks

Thank you to **Kovid Goyal**, the author of kitty, for building such a wonderful terminal, and above all for
adding custom shaders in 0.49. This whole project exists because of that feature. I had wanted to see this
screensaver again for many years, and I never imagined it could live *inside* my terminal.

The shader imports kitty's own `kitty_custom_shader_types` module, which is GPLv3. This project is released
under the same license.

## See also

Other takes on the same screensaver, all independent of this one:
[evangreen/starryn](https://github.com/evangreen/starryn) (Windows),
[lropero/starry-night](https://github.com/lropero/starry-night) (browser),
[rusq/ncscr](https://github.com/rusq/ncscr) (terminal, Go).

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).

Made together with Claude.
