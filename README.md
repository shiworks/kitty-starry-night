# kitty-starry-night

[日本語はこちら](README.ja.md)

![kitty-starry-night: the sea under the harvest moon](assets/sea-tsukimi.png)

A night-sky screensaver that lives *behind* your text in the [kitty](https://sw.kovidgoyal.net/kitty/) terminal.
Stars twinkle on, a skyline grows window by window, a shooting star crosses the sky, and after a while
everything fades out and starts over, somewhere else: a city, a country village, the sea, the mountains,
a highway. An ambient night sky to leave running behind your work.
Look up from your work, and somewhere out the window it is night.

It is written in Slang and runs on kitty's custom shader feature. A small Python script, called from `kitty.conf`
through [`geninclude`](https://sw.kovidgoyal.net/kitty/conf/#kitty-conf), picks the season from the date.
No browser, no resident program.
Your text is never touched: the shader only draws on pixels that still show the plain background.

> Inspired by the "Starry Night" module of After Dark. This is a from-scratch work: it contains no code or
> artwork from the original or from any other implementation. It is not affiliated with or endorsed by the
> makers of After Dark.

## Gallery

| Scenes | Seasons and weather |
|---|---|
| ![Mountains](assets/mountain-campfire.png) | ![Countryside](assets/countryside-fireflies.png) |
| Mountains: a camp by the fire, the moon on the ridge | Countryside in summer: a fireworks festival, fireflies |
| ![Highway in the rain](assets/highway-rain.png) | ![City, Tanabata](assets/city-tanabata.png) |
| Highway in the rain: the lights blur | City at Tanabata: the Milky Way, Orihime and Hikoboshi |
| ![Christmas](assets/christmas-sleigh.png) | ![A moonless night](assets/moonless-stars.png) |
| Christmas: a sleigh with four reindeer crosses the full moon | A moonless night: the stars get restless |

The same scenes can take another colour world. Here is the highway at Christmas in the Cyber palette:

![Highway, Christmas, Cyber palette](assets/Cyber_Highway-christmas.png)

The picture at the top is the sea under the harvest moon, with a whale leaping in front of the rabbit.
All of these are screenshots of kitty with a translucent window over a plain dark-blue wallpaper.

## Requirements

- kitty **0.49** or newer (custom shaders written in Slang)
- Python 3 (a small script picks the season from the date)
- Slang, the shader compiler that kitty itself uses. kitty's official builds include it. If you installed kitty
  from your distribution and kitty complains about the shader, check that Slang (`shader-slang`) is installed;
  see the [Dependencies](https://sw.kovidgoyal.net/kitty/build/#dependencies) section of kitty's build notes.
- Shell integration, only if you want the "command finished" shooting star (it works without it)

## Install

Three files, and one line in `kitty.conf`. In a terminal:

```
mkdir -p ~/.config/kitty/shaders
cd ~/.config/kitty
BASE=https://raw.githubusercontent.com/shiworks/kitty-starry-night/main
curl -fL -o shaders/starry-night.slang $BASE/starry-night.slang
curl -fL -o shaders/click-star.slang $BASE/click-star.slang
curl -fL -o gen-season.py $BASE/gen-season.py
chmod +x gen-season.py
```

Then add this line to `kitty.conf`. If there is another `custom_shaders` line, only the later one takes effect;
to use other shaders together with this one, see "Using other shaders together" below.

```
geninclude gen-season.py
```

Reload the config (`ctrl+shift+f5` by default) or restart kitty. The season is picked from the date
when kitty starts or the config is reloaded.

A translucent window (`background_opacity` below 1) works, but dim dots are harder to see against a busy
wallpaper. The shader makes lit pixels opaque to help.

## Using other shaders together

kitty reads only one `custom_shaders` line (if you write two, only the later one takes effect). To run other kitty
shaders together with this one, such as a cursor trail or a CRT effect, add nothing to `kitty.conf`: write their names
in `EXTRA_SHADERS` at the top of `gen-season.py`.

```
EXTRA_SHADERS = ["cursor-trail-blaze", "crt"]
```

The names are placed after this shader, and all of them are handed to kitty on one line, so the trail or the CRT
effect shows together with the stars. A cursor trail also needs `cursor_trail 1` in `kitty.conf`. The names are those of
the shaders that come with kitty, listed in kitty's
[custom shaders documentation](https://sw.kovidgoyal.net/kitty/custom-shaders/).
I checked it with the cursor trail (`cursor-trail-blaze`), `crt` and `inside-the-matrix`.

## Settings

Everything you will want to change is in the **SETTINGS** block at the top of `starry-night.slang`.
Edit the numbers, save, and reload.

| Setting | What it does |
|---|---|
| `BRIGHTNESS` | Overall brightness. Lower it if it distracts you. |
| `PIXEL_SCALE` | Size of one scene "pixel". `0` picks one from the window height. |
| `PALETTE` | `0` Original, `1` Windows 95/98, `2` Amber, `3` Green, `4` Cyber |
| `SCENE` | Where the night is seen from. `-1` shows them one after another; or fix one. See below. |
| `SHOW_MOON`, `SHOW_SHOOTING_STAR`, `SHOW_PLANE`, `SHOW_AURORA`, `SHOW_RAIN`, `SHOW_THUNDER`, `SHOW_FIREWORKS`, `SHOW_FLASHER`, `SHOW_WHALE` | `true` / `false` for each thing in the sky (the flasher is the red light on a rooftop, or the lighthouse at sea; the whale and the dolphins only appear at sea) |
| `COMMAND_STAR` | A shooting star when a command finishes (needs shell integration; every command counts) |
| `MOON_PHASE` | `0` new moon, `1` full moon, `-1` a different phase every round |
| `MOONLESS_CHANCE` | The chance that a round has no moon at all (`0.20` = one round in five; `0` = always a moon). On those nights the stars in the countryside, the sea and the mountains get brighter and flicker harder |

Timing, sizes and colors live in the "Tunables" section right below, including the heights at which
things fly (`SANTA_Y_MIN`, `FIREWORK_Y_MAX` and so on).

### Scenes

`SCENE` is a separate choice from the season: it decides where you are looking from. The default, `-1`,
takes them in turn, a new one every round (the order is `SCENE_ORDER`). To stay in one place, set its number.

| Value | Scene | What you get |
|---|---|---|
| 0 | City | A skyline that lights up window by window, with a red light blinking on one roof |
| 1 | Countryside | Low hills under a sky full of stars, big ones among them. Farmhouse windows, a street lamp, a car far away on a country road, and every ten minutes or so a small train with lit windows and blinking crossing lights. Paddies and a stream hold the moon and the stars |
| 2 | Sea | Water that mirrors the stars, the moon's path, fireworks. Lights on a far shore, a lighthouse with a turning beam, wind that ruffles the water, now and then a blue whale far out, silvered by the moon (very rarely it leaps), and a pod of dolphins leaping across every few minutes |
| 3 | Mountains | Jagged ridges rimmed by the moon, and the aurora more often. A camp on a meadow: tents lit from inside, a fire with rising sparks that flares when a log goes on, and one to five people sitting round it. In rain everybody is in the tent |
| 4 | Highway | A low skyline far away and an elevated road: headlights and tail lamps, trucks with amber markers, street lamps, now and then a police car. Traffic comes and goes in waves. In rain the lights blur |

### Seasons

The season adds one more layer on top of the night sky. It is chosen by date by `gen-season.py`:
Christmas Dec 20–25, New Year Dec 26–Jan 7, Tanabata Jul 1–7, Summer Jul 8–Aug 31,
Tsukimi Sep 10–Oct 10, Halloween Oct 20–31, Sakura Mar 20–Apr 15. To stay on one season, set `FIXED_SEASON`
at the top of `gen-season.py`.

| Value | Season | What you get |
|---|---|---|
| 0 | none | |
| 1 | Christmas | A big full moon always hangs in the sky. A sleigh with four reindeer (the front one has a red nose) crosses it, as a black silhouette against the moon. While it flies, snow crystals and soft discs of light drift high in the sky |
| 2 | New Year | Big shells climb with a glowing trail and open into streaked balls, several at once |
| 4 | Tanabata | The Milky Way, shimmering and twinkling. Orihime (pink) and Hikoboshi (cyan) drift toward each other over a round, a bridge of light is laid between them, and just before the round ends they meet |
| 5 | Tsukimi | A huge harvest moon with the rabbit leaping across it, and swaying pampas grass at the edges |
| 6 | Sakura | Pink flowers drift down at three depths (a few big soft ones near the window edges, dots far away), now and then a gust sweeps them up along a wavy ribbon, and blossoming branches reach into the top corners. The highway stays calm |
| 7 | Halloween | A big orange full moon, bats, a witch on her broom, and a vampire. While they are about, a violet and green mist drifts low in the sky, the moon carves itself a laughing jack-o'-lantern face, and bats circle round it |
| 8 | Summer | A fireworks festival: shells whistle up from behind the skyline and open into big streaked balls (some with two colours, some golden willows), ending in a crowded finale; a meteor shower whose meteors are marked with small plus signs and crosses, and slowly blinking fireflies in the countryside and the mountains |

### The sky

- **Every round** lasts 12 minutes and opens in the dark. A big meteor crosses the empty sky, then the stars begin to twinkle on a few at a time,
  and only then do the lights come on, from the ground up. At the end everything that comes and goes in the sky leaves first.
  Then the moon is gone, the horizon lightens for a minute like the first light of dawn while the lights go out one by one,
  and it is dark again before the next round begins.
- **The moon** hangs in the upper left from the start (it comes up with the stars) and sinks slowly towards the lower right,
  behind the skyline at the end. It washes out the stars around it, more so the fuller it is. Its light eases off
  right around letters, so text stays readable even where the moon is behind it.
- **Rain** turns the sky overcast: the moon is only a soft glow, the stars thin out, and everything high up
  (aurora, shooting stars, fireworks, aeroplanes, the sleigh) is gone. With `SHOW_THUNDER` the sky now and
  then flashes softly behind the clouds while it rains. No bolt is drawn. When the rain stops the air stays damp for
  about 40 seconds: a wide halo round the moon, a thin mist low over the ground, and the stars coming back slowly.
- **The aurora** is pale and slow, red at the top, and leaves before the stars go out at the end of a round. It never
  shows up while it rains.

## How it works

The picture is a pure function of the pixel position and the time. It keeps no state between frames:
every star, window and shooting star is derived from an integer hash of its cell and of the "cycle" it is
currently in. That is why it can run forever without drifting, and why a round can fade out and restart
cleanly.

kitty tells a shader where the last click was, but not when. So kitty itself starts a second, tiny shader
(`click-star.slang`) at each click, and the star flashes once and fades out.

## Contributing

I am sharing this as it is. **Issues and pull requests may be overlooked, and I will often not be able to reply.**
Please fork it and make it yours.

## Thanks

Thank you to **Kovid Goyal**, the author of kitty, for building such a wonderful terminal, and above all for
adding custom shaders in 0.49. This whole project exists because of that feature. I had wanted to see this
screensaver again for many years, and I never imagined it could live *inside* my terminal.

The shader imports kitty's own `kitty_custom_shader_types` module, which is GPLv3. This project is released
under the same license.

## See also

Others have built the same screensaver in their own ways, all independent of this one. Seeing their work helped me remember the night sky I once knew.
[evangreen/starryn](https://github.com/evangreen/starryn) (Windows),
[lropero/starry-night](https://github.com/lropero/starry-night) (browser),
[rusq/ncscr](https://github.com/rusq/ncscr) (terminal, Go).

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).

Made together with Claude.
