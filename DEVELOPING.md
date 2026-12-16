# Developing and testing

Waiting for a plane or an aurora to turn up is slow. These switches let you see everything quickly.

## Speed things up

In the SETTINGS block of `starry-night.slang`:

- `TEST_RATE` : `1.0` is normal. With `20.0`, everything that happens now and then comes 20 times as
  often, and a round of the build-up (normally 12 minutes) lasts 15 seconds.
- `TEST_ALWAYS` : `true` makes every visitor and event come in every one of its time slots.
  Things that last a long time (aurora, rain) are then on nearly all the time.

Both are for testing only. Put them back (`1.0` and `false`) for normal use.

## Without editing the file

If you start kitty with `geninclude gen-season.py`, you can set them from the shell when kitty starts:

    STARRY_SEASON=7 STARRY_TEST_RATE=20 kitty              # Halloween, fast
    STARRY_SEASON=3 STARRY_TEST_ALWAYS=1 kitty             # Valentine, every slot
    STARRY_TEST_RATE=10 STARRY_TEST_ALWAYS=1 kitty         # everything, today's season

`STARRY_SEASON` takes 0 to 8 (see the table in README.md).
`STARRY_SCENE` takes 0 (city) or 2 (sea); the other scenes are not made yet.
    STARRY_SCENE=2 STARRY_SEASON=5 kitty                   # the sea under the harvest moon
Do not start another kitty from inside one that was started like this: it inherits the variables.

## Check that it compiles

The shader is plain Slang. Any change can be checked by kitty itself: reload the configuration
(`ctrl+shift+f5`) and kitty reports a compile error in a window.

## Did kitty pick up my edit?

The first lines of `starry-night.slang` carry a `Revision:` line. After copying the file, compare:

    grep Revision starry-night.slang ~/.config/kitty/shaders/starry-night.slang
