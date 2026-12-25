#language slang 2026
// Starry Night for kitty.
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Revision: 2026-12-25 a   (Christmas: Santa's sack is white instead of red; the lights of the buildings are almost switched off right around text)
// To see which revision kitty is really using, compare this line in the repository
// and in your kitty config directory:
//     grep Revision starry-night.slang ~/.config/kitty/shaders/starry-night.slang
//
// An original, from-scratch shader inspired by the "Starry Night" module of
// After Dark. It contains no code or artwork from the original program or from
// any other implementation. It only uses the custom shader API of kitty 0.49+.
//
// The effect is a pure function of the pixel position and the time, so it keeps
// no state between frames. Every star, window and shooting star is derived from
// an integer hash of its cell and of the "cycle" it is currently in.
//
// Install: save as <kitty config dir>/shaders/starry-night.slang and put
//     custom_shaders starry-night
// in kitty.conf.

import kitty_custom_shader_types;

// ===========================================================================
// SETTINGS  -  what to show. Everything you will want to change is here.
// Below this block there are fine tunables (timing, sizes, colors).
// ===========================================================================

// Overall brightness of everything this shader draws (0 = invisible).
static const float BRIGHTNESS = 0.70;
// Size of one "pixel" of the scene. 0 = choose from the window height,
// otherwise a fixed multiplier (1, 2, 3 ...).
static const float PIXEL_SCALE = 2.0;

// Color palette, pick one by number (colors are linear RGB):
//   0 = Original : cool white and pale blue
//   1 = Windows  : Windows 95/98 colours: navy blue, teal, silver, white
//   2 = Amber    : warm white stars, orange windows
//   3 = Green    : phosphor green, like an old terminal
//   4 = Cyber    : dark violet, magenta, cyan and ice blue
// Every scene is coloured by the palette, not only the stars and windows: the light the shader
// adds is regraded by how bright it is (see PALETTE_STRENGTH).
static const int PALETTE = 0;

// Season, pick one by number. Each one is a layer that is drawn on top of the
// normal night sky:
//   0 = none
//   1 = Christmas : a sleigh with two reindeer crosses the sky now and then
//   2 = New Year  : fireworks go up all the time, a few at once
//   4 = Tanabata  : the Milky Way, and two stars that meet over a bridge of light
//   5 = Tsukimi   : a big harvest moon with a rabbit on it, and pampas grass
//   6 = Sakura    : cherry petals drift down
//   7 = Halloween : bats, a witch on her broom, and a vampire
//   8 = Summer    : a fireworks festival, a meteor shower, and fireflies low over the ground
static const int SEASON = 0;

// Scene: the place the night sky is seen from. -1 shows them one after another, a new one
// every round (the order is in SCENE_ORDER). Or fix one by its number:
//   0 = City         : a skyline of lit windows
//   1 = Countryside  : low hills, farmhouse windows, a small train, a stream of stars
//   2 = Sea          : the stars and the moon in the water, a far shore, a lighthouse, a whale and the wind
//   3 = Mountains    : jagged ridges, a camp with a fire, tents and a few people
//   4 = Highway      : a far skyline and an elevated road with headlights and street lamps
static const int SCENE = -1;
static const int SCENE_ORDER[5] = { 0, 2, 1, 3, 4 };

// The scene being shown now. It is worked out once per pixel at the start of scene().
static int g_scene = 0;
static float g_whale_moon = 0.0;  // how brightly the moon lights things at sea (0 = not at all)
static float g_moon_gx = 0.0;     // where the moon is, in scene pixels from the left
static uint g_round_n = 0u;       // which round this is, for things laid out afresh every round
static float g_riot = 0.0;        // how rowdy the stars are in a round without a moon (1 = fully, 0 = calm)
static float g_riot_on = 0.0;     // 1 for the whole of such a round, for things that cannot change in the middle
static float g_round_ph = 0.35;   // how far the round has got (0..1), for things that go out late in the night
// The light of the moon and the dawn, kept apart so that it can be
// shaded near text; see the end of fragment_main.
static float3 g_moon_fx = float3(0.0);
// The lights of the buildings (windows and rooftop flashers), kept apart for the same reason.
static float3 g_bld_fx = float3(0.0);

// Things in the sky, true = show, false = hide.
static const bool SHOW_MOON = true;           // drifts across the sky, a new phase every round
static const bool SHOW_SHOOTING_STAR = true;  // including the one that opens each round
static const bool SHOW_PLANE = true;          // a distant aeroplane now and then
static const bool SHOW_AURORA = true;         // rare, slow curtains of light
static const bool SHOW_RAIN = true;           // rare, thin slanted streaks
static const bool SHOW_THUNDER = true;        // while it rains, the sky now and then flashes softly (needs SHOW_RAIN)
static const bool SHOW_FIREWORKS = true;      // rare, a small show far away
static const bool SHOW_FLASHER = true;        // one red light blinking on a rooftop (a lighthouse at sea)
static const bool SHOW_WHALE = true;          // sea scene only: a blue whale far out, now and then

// Reactions to what you do.
static const bool COMMAND_STAR = true;  // a shooting star when a command finishes (needs shell integration)
static const bool CLICK_STAR = true;    // a star where you last clicked the left mouse button

// Moon phase: 0 = new moon, 1 = full moon, -1 = a different phase every round.
static const float MOON_PHASE = -1.0;
// Some rounds have no moon at all, only the stars and then the dawn. This is the
// chance that a round is one of them (0 = every round has its moon). The moon is
// always there on the festival nights (Valentine, Tsukimi, Halloween). It does
// not matter when SHOW_MOON is false: then there is never a moon.
// When the moon stays away the stars make a racket (the countryside, the sea and the mountains).
static const float RIOT_BRIGHT = 0.9;     // how much brighter the stars are
static const float RIOT_TWINKLE = 0.92;   // how hard they flicker (the ordinary sky is STAR_TWINKLE)
static const float RIOT_LAYER3 = 0.7;     // a third layer of stars, at this brightness
static const float RIOT_BIG = 2.0;        // how many more big stars
static const float RIOT_METEOR = 1.5;     // how many more shooting stars
static const float MOON_EARTHSHINE = 0.03;   // how faintly the dark part of a crescent shows (0 = not at all)
static const float MOONLESS_CHANCE = 0.20;
// For testing: 1 = always a moon, 0 = never, -1 = as MOONLESS_CHANCE says.
static const int MOON_FORCE = -1;

// For testing, to see things without waiting (see the top of gen-season.py). Leave them as they are for normal use.
//   TEST_RATE   1 = normal. 20 = everything comes 20 times as often and a round is 20 times shorter.
//   TEST_ALWAYS true = every visitor and event comes in every one of its time slots.
static const float TEST_RATE = 1.0;
static const bool TEST_ALWAYS = false;

// ===========================================================================
// Tunables
// ===========================================================================


// Stars: at most one star per cell of STAR_CELL x STAR_CELL scene pixels.
static const float STAR_CELL = 10.0;
// Chance that a cell holds a star, scaled up near the top of the window.
static const float STAR_DENSITY = 0.55;
// How long a star stays before it moves elsewhere: STAR_LIFE_MIN plus up to
// STAR_LIFE_SPAN seconds, each star with its own length. Shorter = busier sky.
static const uint STAR_LIFE_MIN = 4u;
static const uint STAR_LIFE_SPAN = 14u;
// Fade in/out time of a star, in seconds.
static const float STAR_FADE = 1.0;
// How strongly stars shimmer (0 = steady light, 1 = flicker down to black).
static const float STAR_TWINKLE = 0.5;
// How slowly a new star fades in while the sky fills up: smaller = slower.
static const float STAR_JOIN_SOFTNESS = 8.0;

// Skyline: height of the tallest buildings as a fraction of the window height.
static const float BUILDING_MAX = 0.30;
// Flight heights, as fractions of the window height measured from the bottom
// (the tallest building reaches BUILDING_MAX). Each flyer picks a height
// between its MIN and MAX each time it appears. Other things that live at a
// certain height (fireflies, etc.) should get their band here too.
// The sleigh is drawn in front of the skyline, so it may skim the roofs or cross
// right over the buildings. The others fly just above the roofs.
static const float SANTA_Y_MIN   = 0.22;
static const float SANTA_Y_MAX   = 0.40;
static const float WITCH_Y_MIN   = 0.36;
static const float WITCH_Y_MAX   = 0.52;
static const float VAMPIRE_Y_MIN = 0.36;
static const float VAMPIRE_Y_MAX = 0.54;
static const float BAT_Y_MIN     = 0.34;
static const float BAT_Y_MAX     = 0.70;
// One of the tallest buildings in the back row carries a blinking red light.
// It is every BEACON_EVERY-th building: smaller = more of them, larger = fewer.
static const uint BEACON_EVERY = 12u;
// How fast the skyline creeps left, in scene pixels per second.
static const float PAN_SPEED = 0.2;
// Chance that a window of a building can ever light up.
static const float WINDOW_DENSITY = 0.70;

// Average number of seconds between shooting stars (whole seconds).
static const float SHOOTING_STAR_PERIOD = 18.0;

// Build-up: the sky starts empty, the stars come first, then the windows light
// up one by one. After a while everything fades out and starts over.
// Length of one round in seconds, counted from when kitty started.
// 0 = no build-up, the full scene is shown all the time.
static const uint BUILDUP_PERIOD = 720u;   // 12 minutes: an hour holds the five scenes exactly once
// Fractions of a round: stars are complete at STARS_DONE, windows start at
// WINDOWS_START and are complete at WINDOWS_DONE, the fade-out begins at FADE_START.
// They are written in seconds of a normal 720-second round, so the build-up takes the same
// time however long the round is: about 40 s for the stars, 1.5 minutes for the windows, and
// the last minute is the dawn, in which the moon is gone and the windows go out.
static const float STARS_DONE = 42.0 / 720.0;
static const float WINDOWS_START = 12.0 / 720.0;
static const float WINDOWS_DONE = 78.0 / 720.0;
// While the windows light up, the low ones come first (0 = in any order, 1 = strictly from the
// ground up) and each fades in over about 1/WINDOW_JOIN_SOFTNESS of the build-up.
static const float WINDOW_LOW_FIRST = 0.65;
static const float WINDOW_JOIN_SOFTNESS = 8.0;
static const float FADE_START = 1.0 - 60.0 / 720.0;
// Seconds of empty dark sky at the start of a round, before its opening
// shooting star. Only used when BUILDUP_PERIOD is not 0.
static const float OPENING_DELAY = 2.0;        // seconds of pure darkness at the start of every round
static const float OPENING_METEOR_DUR = 1.7;   // seconds the big opening meteor takes to cross; the stars begin when it is over

// Rare visitors in the sky. Time is cut into slots, and every slot has a
// chance that a visitor shows up somewhere inside it.
// An aeroplane with blinking lights, crossing the sky in 40 to 70 seconds.
static const uint PLANE_SLOT = 120u;        // seconds per slot
static const float PLANE_CHANCE = 0.5;      // 0 = never. 0.5 = about one every 4 minutes
// A UFO that darts across the sky and hovers in between, for about 10 seconds.
static const uint UFO_SLOT = 60u;           // seconds per slot
static const float UFO_CHANCE = 0.012;      // 0 = never. 0.012 = about one every 80 minutes
                                            // (set 1.0 to see one every minute, for testing)

// More sky events, same idea as the aeroplane and the UFO above.
// Aurora: slow curtains of green light that turn violet higher up.
static const uint AURORA_SLOT = 900u;       // seconds per slot
static const float AURORA_CHANCE = 0.05;    // about once every 5 hours (every 1.5 hours in the mountains), for 3 to 4 minutes: lucky if you see it
// Scenes can raise this to make the aurora more common (the mountains use 3).
static const float AURORA_RATE = 1.0;
static const float AURORA_BRIGHTNESS = 0.22;   // it used to be 0.40
static const float AURORA_SWAY = 1.0;          // how fast it moves: 1 = normal
// Rain: thin slanted streaks falling over the whole window.
static const uint RAIN_SLOT = 600u;
static const float RAIN_CHANCE = 0.20;      // about once every 50 minutes, for 1.5 to 3 minutes
static const float RAIN_DENSITY = 0.35;     // how many columns have a drop (0 to 1)
static const float RAIN_SLANT = 0.25;       // how much the streaks lean
// Fireworks: a show far away, bursts every 3 seconds for about 40 seconds.
static const uint FIREWORKS_SLOT = 900u;
static const float FIREWORKS_CHANCE = 0.15; // about once every 100 minutes
// Height of the bursts as a fraction of the window height (the tallest building
// reaches BUILDING_MAX). Real shells burst at 300 to 800 m, so most of them stay low.
static const float FIREWORK_Y_MIN = 0.34;
static const float FIREWORK_Y_MAX = 0.54;
// Now and then a big shell: higher, wider, with a glow. Chance per burst.
static const float BIG_FIREWORK_CHANCE = 0.10;
static const float FIREWORK_BIG_Y_MIN = 0.55;
static const float FIREWORK_BIG_Y_MAX = 0.70;
// The heights above are written for the city. fly_y() lifts the low end of them in
// scenes where the lowest part of the window is water or ground (see SCENE_FLOOR).
static const float FLY_MIN = 0.22;     // the lowest height used anywhere above
static const float FLY_TOP = 0.70;     // the highest
// Summer: a fireworks festival now and then, with a finale at the end.
static const uint FESTIVAL_SLOT = 600u;
static const float FESTIVAL_CHANCE = 0.50;
static const float FINALE_SECONDS = 14.0;
// The big shells of the festival (and of New Year): a shell climbs for GRAND_RISE seconds with
// a trail, then opens into a ball of long streaks that sag and fade over GRAND_LIFE seconds.
static const float GRAND_RISE = 1.0;
static const float GRAND_LIFE = 3.6;
static const float GRAND_INTERVAL = 1.1;      // seconds between shells at the festival
static const uint GRAND_SPARKS = 120u;
// Summer: a meteor shower now and then, a new shooting star every METEOR_INTERVAL seconds.
static const uint METEOR_SLOT = 600u;
static const float METEOR_CHANCE = 0.40;
static const float METEOR_INTERVAL = 0.9;
// Summer: fireflies stay in the lowest part of the window (fraction of its height).
// Fireflies do not belong in a city, so they are off here. The countryside and
// mountain scenes will turn them on.
static const bool FIREFLIES_IN_CITY = false;
static const float FIREFLY_Y_MAX = 0.20;
// The sea scene: where the horizon is (fraction of the window height).
static const float SEA_HORIZON = 0.26;
static const float MOON_PATH_BRIGHTNESS = 0.60;   // the moon's path on the water: 1 = as bright as the moon
// A whale: about once every 20 minutes, and one visit in WHALE_JUMP_CHANCE leaps.
static const uint WHALE_SLOT = 600u;
static const float WHALE_CHANCE = 0.50;
static const float WHALE_SCALE = 3.0;          // size: 1 = tiny and far, 3 = big and near
static const float WHALE_JUMP_CHANCE = 0.06;
// Dolphins: a small pod leaps across, about once every five minutes (never with the whale).
static const uint DOLPHIN_SLOT = 150u;
static const float DOLPHIN_CHANCE = 0.50;
static const float FIREFLY_DENSITY = 0.35;     // share of cells that hold one
static const float3 FIREFLY_COLOR = float3(0.75, 1.00, 0.30);

static const float MOON_RADIUS = 12.0;      // in scene pixels
static const float MOON_RADIUS_HEART = 40.0;   // the heart-shaped moon of the 14th of February: wider than the saucer's heart
static const float MOON_RADIUS_HALLOWEEN = 24.0;
static const float MOON_RADIUS_XMAS = 24.0;      // the Christmas moon: always there, always full, twice the ordinary one
static const float HARVEST_MOON_RADIUS = 36.0;   // the Tsukimi moon: three times the ordinary one
// The moon hangs in the upper left from the start of a round (it fades in with the stars)
// and slowly sinks towards the lower right, behind the skyline at FADE_START.
// MOON_Y_HIGH / MOON_Y_LOW are fractions of the window height.
static const float MOON_Y_LOW = 0.04;
static const float MOON_Y_HIGH = 0.66;
static const float MOON_END_MOUNTAINS = 0.38;   // where the moon touches the ridge at the end of a round
static const float MOON_END_COUNTRY = 0.28;
static const float MOON_SET_START = 0.76;     // from here it dims a little as it nears the horizon
static const float MOON_RISE_START = 0.01;    // fade-in, counted from the end of the opening
static const float MOON_RISE_END = 0.07;
// After the rain: the sky stays damp and glowing for this long (seconds).
static const float RAIN_AFTER = 40.0;
// How bright the dawn glow gets (0 to 1).
static const float DAWN_BRIGHTNESS = 0.22;
// How much the stars near the moon are washed out at full moon (0 to 1), and
// how much rain dims the moon (0 to 1).
static const float MOON_WASH = 0.85;
static const float RAIN_MOON_DIM = 0.92;
// Rain is an overcast sky: the moon is nearly hidden (RAIN_MOON_DIM), the stars thin
// out (STAR_RAIN_DIM), and everything high up (aurora, shooting stars, meteors,
// fireworks, aeroplanes, the sleigh, the UFO) is gone. Fliers below the clouds stay.
// Thunder: how bright the flash is, and how much the rain dims the stars (0 to 1).
static const float THUNDER_BRIGHTNESS = 0.16;
static const float STAR_RAIN_DIM = 0.80;
static const float3 THUNDER_COLOR = float3(0.60, 0.70, 1.00);
static const uint THUNDER_SLOT = 6u;          // seconds; each slot may hold one flash
static const uint SANTA_SLOT = 120u;        // Christmas: how often the sleigh may come (seconds)
static const float SANTA_CHANCE = 0.7;      // chance per slot
static const uint VALENTINE_SLOT = 180u;    // Valentine: how often a heart may be drawn
static const float VALENTINE_CHANCE = 0.35; // chance per slot
static const float HEART_SCALE = 2.6;       // size of the heart

// Seasonal layers: how often they come, and a few sizes.
static const float PETAL_DENSITY = 0.35;     // Sakura: how many petals there are (0 to 1)
static const float PETAL_BIG = 1.0;          // Sakura: how many big soft petals near the edges (1 = default, 0 = none)
static const float PETAL_WIND = 1.0;         // Sakura: how hard the gusts blow (0 = no wind)

static const float3 AURORA_LOW = float3(0.20, 1.00, 0.50);
static const float3 AURORA_MID = float3(0.95, 0.30, 0.75);    // pink, where the green gives way
static const float3 AURORA_HIGH = float3(1.00, 0.12, 0.15);   // red, at the top
static const float3 MOON_COLOR = float3(1.00, 0.95, 0.80);
static const float3 RAIN_COLOR = float3(0.55, 0.65, 0.85);
static const float3 FIREWORK_COLORS[4] = {
    float3(1.00, 0.80, 0.30), float3(1.00, 0.30, 0.30), float3(0.30, 0.90, 1.00), float3(0.50, 1.00, 0.50) };

// Multiplier applied while the active window shows the alternate screen
// (vim, less, htop ...). 1 = no change, 0 = hide everything.
static const float ALT_SCREEN_DIM = 0.35;
// Moonlight is weakened right around text, so that white letters stay readable over the moon:
// within about TEXT_SHADE_RADIUS pixels of a letter the moon's light is cut by up to
// TEXT_SHADE_STRENGTH (0 to 1). TEXT_SHADE_GAIN is how quickly it gets there as more of
// the surroundings are text. Set the strength to 0 to turn it off.
static const float TEXT_SHADE_STRENGTH = 0.92;
static const float TEXT_SHADE_GAIN = 3.0;
static const float TEXT_SHADE_RADIUS = 1.0;   // 1 = rings of 2, 4 and 6 pixels; raise it on high-dpi screens
// The lights of the buildings (the windows and the rooftop flashers of the city and of the
// skyline behind the highway) are held back around text in the same way, but much harder, so
// that they never sit on top of letters: right next to text they are cut by up to
// BUILDING_SHADE_STRENGTH (0.9 = almost gone, 1 = gone). BUILDING_SHADE_GAIN is how quickly
// they get there. Set the strength to 0 to turn it off. They come back as soon as the text goes.
static const float BUILDING_SHADE_STRENGTH = 0.9;
static const float BUILDING_SHADE_GAIN = 6.0;

static const float3 STAR_PALETTE[5] = {
    float3(0.85, 0.90, 1.00), float3(0.55, 0.65, 1.00), float3(1.00, 0.90, 0.70),
    float3(0.60, 1.00, 0.70), float3(0.80, 0.70, 1.00) };
static const float3 WINDOW_PALETTE[5] = {
    float3(0.80, 0.88, 1.00), float3(1.00, 0.70, 0.12), float3(1.00, 0.55, 0.15),
    float3(0.30, 1.00, 0.40), float3(1.00, 0.45, 0.85) };
static const float3 FLASHER_PALETTE[5] = {
    float3(1.00, 0.10, 0.08), float3(1.00, 0.10, 0.08), float3(1.00, 0.10, 0.08),
    float3(1.00, 0.30, 0.10), float3(0.20, 0.90, 1.00) };
static const float3 SHOOTING_PALETTE[5] = {
    float3(1.00, 0.80, 0.75), float3(1.00, 0.80, 0.75), float3(1.00, 0.85, 0.50),
    float3(0.70, 1.00, 0.80), float3(1.00, 0.70, 1.00) };

static const float3 STAR_TINT = STAR_PALETTE[PALETTE];
static const float3 WINDOW_COLOR = WINDOW_PALETTE[PALETTE];
static const float3 FLASHER_COLOR = FLASHER_PALETTE[PALETTE];
static const float3 SHOOTING_STAR_COLOR = SHOOTING_PALETTE[PALETTE];

// How far the whole picture is pushed onto the palette's colour ramp (0 = not at all, 1 = fully),
// per palette. The Original palette is left as it is.
static const float PALETTE_STRENGTH[5] = { 0.0, 0.80, 0.97, 0.90, 0.90 };
// Seasonal moons (Valentine, Tsukimi, Halloween) keep their own colour and move only this share
// of the way towards the palette.
static const float PALETTE_SEASON_MOON = 0.5;

// The colour ramp of the palette: t = 0 for the dimmest light, 1 for the brightest. The
// result has its brightest channel at 1, so it can be scaled by the light's own brightness.
// h (0..1) says which way the bright light of one small patch of the picture goes in Cyber:
// most go cyan, some go pink, like the signs of a neon street.
float3
palette_ramp(float t, float h) {
    if (PALETTE == 1) {   // Windows 95/98: navy-leaning blue, teal, silver, white
        float3 a = float3(0.25, 0.35, 1.00);
        float3 b = float3(0.10, 0.85, 0.85);
        float3 c = float3(0.85, 0.85, 0.90);
        float3 d = float3(1.00, 1.00, 1.00);
        return t < 0.40 ? lerp(a, b, t / 0.40) : (t < 0.75 ? lerp(b, c, (t - 0.40) / 0.35) : lerp(c, d, (t - 0.75) / 0.25));
    }
    if (PALETTE == 2) {   // Amber: burnt sienna, sunset orange, golden hour, soft amber
        float3 a = float3(1.00, 0.38, 0.09);
        float3 b = float3(1.00, 0.52, 0.15);
        float3 c = float3(1.00, 0.70, 0.36);
        float3 d = float3(1.00, 0.88, 0.68);
        return t < 0.30 ? lerp(a, b, t / 0.30) : (t < 0.60 ? lerp(b, c, (t - 0.30) / 0.30) : lerp(c, d, (t - 0.60) / 0.40));
    }
    if (PALETTE == 3) return lerp(float3(0.20, 1.00, 0.35), float3(0.78, 1.00, 0.82), smoothstep(0.6, 1.0, t));
    if (PALETTE == 4) {   // Cyber: dark indigo, periwinkle, then neon cyan or hot pink, then ice white
        float3 indigo = float3(0.28, 0.30, 0.80);
        float3 peri = float3(0.55, 0.62, 0.98);
        float3 neon = h < 0.62 ? float3(0.02, 0.90, 1.00) : float3(1.00, 0.20, 0.62);
        float3 ice = float3(0.94, 0.97, 1.00);
        return t < 0.40 ? lerp(indigo, peri, t / 0.40) : (t < 0.75 ? lerp(peri, neon, (t - 0.40) / 0.35) : lerp(neon, ice, (t - 0.75) / 0.25));
    }
    return float3(1.0);
}

// Push some light onto the palette's ramp, keeping its brightness.
float3
palette_grade(float3 c, float s, float h) {
    if (PALETTE == 0 || s <= 0.0) return c;
    float lum = dot(c, float3(0.30, 0.59, 0.11));
    float3 g = palette_ramp(saturate(lum * 1.2), h) * (lum * 1.1);
    return lerp(c, g, s);
}

// Test speed-up (see TEST_RATE and TEST_ALWAYS above). With the normal settings
// these functions return their input unchanged.
// A time slot, made shorter by TEST_RATE but never shorter than the longest
// thing that has to fit in it.
uint
fast_slot(uint s, float longest) {
    float r = max(TEST_RATE, 1.0);
    return max(uint(float(max(s, 1u)) / r), uint(longest) + 1u);
}

// The length of a round of the build-up.
uint
round_len() {
    float r = max(TEST_RATE, 1.0);
    return max(uint(float(max(BUILDUP_PERIOD, 1u)) / r), 10u);
}

// The opening (darkness, then the big meteor) is meant to last about 4 s. In a
// test with a very short round it is squeezed so that it still fits.
float
opening_scale(float period) {
    return min(1.0, 0.2 * period / (OPENING_DELAY + OPENING_METEOR_DUR + 1.7));
}

// The chance of a visitor. 0 stays 0, so a switched-off visitor stays off.
float
fast_chance(float c) {
    return (TEST_ALWAYS && c > 0.0) ? 1.0 : c;
}

// ---------------------------------------------------------------------------
// Skyline layers, from the back (0) to the front (2)
// ---------------------------------------------------------------------------

static const int LAYERS = 3;
static const float LAYER_SLOT[3] = { 64.0, 46.0, 34.0 };   // slot width, scene pixels
static const float LAYER_HEIGHT[3] = { 1.0, 0.70, 0.45 };  // fraction of BUILDING_MAX
static const float LAYER_PAN[3] = { 0.4, 0.7, 1.0 };       // relative pan speed
static const float LAYER_LIGHT[3] = { 0.5, 0.75, 1.0 };    // window brightness (depth)

// ---------------------------------------------------------------------------
// Hashing
// ---------------------------------------------------------------------------

uint
pcg(uint v) {
    uint s = v * 747796405u + 2891336453u;
    uint w = ((s >> ((s >> 28u) + 4u)) ^ s) * 277803737u;
    return (w >> 22u) ^ w;
}

uint
hash2(uint a, uint b) {
    return pcg(a + pcg(b));
}

uint
hash3(uint a, uint b, uint c) {
    return pcg(a + pcg(b + pcg(c)));
}

// A float in [0, 1) from a hash.
float
rnd(uint h) {
    return float(h >> 8) * (1.0 / 16777216.0);
}

// Another independent float in [0, 1) from the same hash, selected by k.
float
rnd(uint h, uint k) {
    return rnd(pcg(h ^ (k * 2654435769u)));
}

// ---------------------------------------------------------------------------
// Time cycles
// ---------------------------------------------------------------------------

// Every cell lives in its own repeating cycle of its own length and phase.
struct Cycle {
    uint n;        // number of the current cycle, changes the cell's random choices
    float u;       // progress through the current cycle, [0, 1)
    float period;  // length of the cycle in seconds
};

Cycle
cycle_of(uint h, uint ts, float fr, uint min_period, uint span) {
    uint period = min_period + pcg(h ^ 2776012211u) % span;
    uint phase = pcg(h ^ 1674388885u) % period;
    uint tt = ts + phase;
    Cycle c;
    c.n = tt / period;
    c.u = (float(tt % period) + fr) / float(period);
    c.period = float(period);
    return c;
}

// Fades in from a, holds, fades out towards b. u, a and b are cycle progress.
float
envelope(float u, float a, float b, float fade_seconds, float period) {
    float f = min(fade_seconds / period, 0.5 * (b - a));
    return smoothstep(a, a + f, u) * (1.0 - smoothstep(b - f, b, u));
}

// ---------------------------------------------------------------------------
// Stars
// ---------------------------------------------------------------------------

float3
star_at(float2 p, float U, float H, uint ts, float fr, float growth) {
    float cell_size = STAR_CELL * U;
    float2 cell = floor(p / cell_size);
    uint cx = uint(int(cell.x));
    uint cy = uint(int(cell.y));
    uint h = hash2(cx, cy);
    Cycle c = cycle_of(h, ts, fr, STAR_LIFE_MIN, STAR_LIFE_SPAN);
    uint hn = hash2(h, c.n);

    // More stars towards the top of the window than near the ground.
    float fy = saturate((cell.y + 0.5) * cell_size / H);
    float density = STAR_DENSITY * lerp(0.15, 1.9, fy * fy);
    if (rnd(hn, 0u) > density) return float3(0.0);

    // The star sits on a pixel of the scene grid somewhere inside its cell,
    // and moves to a new spot every cycle.
    float2 origin = cell * cell_size +
                    float2(floor(rnd(hn, 1u) * STAR_CELL), floor(rnd(hn, 2u) * STAR_CELL)) * U;
    if (!(all(p >= origin) && all(p < origin + U))) return float3(0.0);

    float env = envelope(c.u, 0.0, 1.0, STAR_FADE, c.period);
    // Every cell joins in at its own fixed point of the build-up.
    // The threshold leans towards 1 (square root), so only a few stars are there at
    // first and the sky fills up gradually; each one also fades in slowly.
    env *= saturate((growth - sqrt(rnd(h, 9u))) * STAR_JOIN_SOFTNESS);
    // Quick shimmer, a new random brightness ten times a second.
    uint tick = g_riot > 0.0 ? ts * 18u + uint(fr * 18.0) : ts * 10u + uint(fr * 10.0);
    env *= lerp(1.0, rnd(hash2(h, tick)), lerp(STAR_TWINKLE, RIOT_TWINKLE, g_riot));
    float3 col = STAR_TINT * float3(0.85 + 0.15 * rnd(hn, 3u), 0.85 + 0.15 * rnd(hn, 4u), 0.85 + 0.15 * rnd(hn, 5u));
    float mag = 0.55 + 0.45 * rnd(hn, 6u);
    return col * (mag * env * (1.0 + RIOT_BRIGHT * g_riot));
}

// ---------------------------------------------------------------------------
// Shooting stars
// ---------------------------------------------------------------------------

// One shooting star, described by the hash h, lt seconds after it started.
float3
streak(float2 p, float U, float W, float H, uint h, float lt, float fixed_sgn, float fixed_ang) {
    float dur = 0.35 + 0.70 * rnd(h, 1u);          // seconds the head travels
    if (lt < 0.0 || lt > dur + 0.5) return float3(0.0);

    float2 start = float2(rnd(h, 3u) * W, H * (0.40 + 0.55 * rnd(h, 4u)));
    float ang = fixed_sgn != 0.0 ? fixed_ang + 0.12 * rnd(h, 5u) : 0.1 + 0.5 * rnd(h, 5u);
    float sgn = fixed_sgn != 0.0 ? fixed_sgn : (rnd(h, 6u) < 0.5 ? -1.0 : 1.0);
    float2 dir = float2(sgn * cos(ang), -sin(ang));
    float speed = (500.0 + 900.0 * rnd(h, 7u)) * U;

    float run = min(lt, dur);
    float2 head = start + dir * (speed * run);
    float len = min(speed * run, speed * 0.18);
    float2 tail = head - dir * len;

    float2 ab = head - tail;
    float s = saturate(dot(p - tail, ab) / max(dot(ab, ab), 0.001));
    float dist = length(p - (tail + ab * s));

    float fade = 1.0 - saturate((lt - dur) / 0.5);
    // In a meteor shower (fixed_sgn != 0) every head is a small "+", "x" or "*", and now
    // and then a thick one falls, so a shower cannot be mistaken for a lone shooting star.
    bool shower = fixed_sgn != 0.0;
    bool thick = shower && rnd(h, 12u) < 0.12;
    float wd = thick ? 2.6 : 1.0;
    float line = (1.0 - smoothstep(0.2 * U * wd, 1.4 * U * wd, dist)) * s * s;
    float3 acc = SHOOTING_STAR_COLOR * (line * fade * (thick ? 1.3 : 1.0));
    if (shower && lt <= dur) {
        float2 gg = floor(p / U) - floor(head / U);
        float ax = abs(gg.x);
        float ay = abs(gg.y);
        float rr = thick ? 4.0 : 2.0;
        int kind = int(floor(rnd(h, 11u) * 3.0));
        bool plus = (ax == 0.0 || ay == 0.0) && max(ax, ay) <= rr;
        bool cross = ax == ay && ax <= rr;
        bool on = kind == 0 ? plus : (kind == 1 ? cross : (plus || cross));
        if (on) acc = SHOOTING_STAR_COLOR * (thick ? 1.4 : 1.1);
    }
    return acc;
}

// The opening meteor: big, bright and slow, with a long tail and a glow. It
// crosses the black sky at the start of every round. lt is in seconds since it
// came into view.
float3
opening_meteor(float2 p, float U, float W, float H, uint h, float lt) {
    float dur = OPENING_METEOR_DUR;
    if (lt < 0.0 || lt > dur + 1.2) return float3(0.0);
    float sgn = rnd(h, 6u) < 0.5 ? -1.0 : 1.0;
    float ang = 0.12 + 0.12 * rnd(h, 5u);
    float2 dir = float2(sgn * cos(ang), -sin(ang));
    float2 start = float2(sgn > 0.0 ? -0.04 * W : 1.04 * W, H * (0.72 + 0.20 * rnd(h, 4u)));
    float speed = 1.12 * W / (cos(ang) * dur);
    float run = min(lt, dur);
    float2 head = start + dir * (speed * run);
    float len = min(speed * run, 0.42 * W);
    float2 tail = head - dir * len;
    float2 ab = head - tail;
    float s = saturate(dot(p - tail, ab) / max(dot(ab, ab), 0.001));
    float dist = length(p - (tail + ab * s));
    float fade = 1.0 - saturate((lt - dur) / 1.2);
    float core = (1.0 - smoothstep(0.6 * U, 3.8 * U, dist)) * pow(s, 1.5);
    float glow = 0.28 * (1.0 - smoothstep(0.0, 17.0 * U, dist)) * s * s;
    return SHOOTING_STAR_COLOR * ((core * 1.25 + glow) * fade);
}

float3
shooting_star(float2 p, float U, float W, float H, uint ts, float fr, float gate) {
    // Every round of the build-up opens with the big meteor across the black
    // sky, OPENING_DELAY seconds after the round has begun. No other shooting
    // star shows up until the sky has started to fill.
    if (BUILDUP_PERIOD > 0u) {
        uint rp = round_len();
        float rt = float(ts % rp) + fr;
        float sc = opening_scale(float(rp));
        if (rt < (OPENING_DELAY + OPENING_METEOR_DUR + 1.7) * sc) {
            return opening_meteor(p, U, W, H, hash2(ts / rp, 4242u), (rt - OPENING_DELAY * sc) / sc);
        }
    }
    if (gate <= 0.0) return float3(0.0);

    // Otherwise, now and then, at a random time within each period.
    uint P = fast_slot(uint(SHOOTING_STAR_PERIOD), 4.0);
    uint h = hash2(ts / P, 9001u);
    if (rnd(h, 0u) > 1.0 - 0.15 * lerp(1.0, RIOT_METEOR, g_riot_on)) return float3(0.0);
    float t0 = rnd(h, 2u) * (float(P) - 3.0);      // start, seconds into this period
    return streak(p, U, W, H, h, float(ts % P) + fr - t0, 0.0, 0.0) * gate;
}

// ---------------------------------------------------------------------------
// Aeroplane and UFO
// ---------------------------------------------------------------------------

// A distant aeroplane: a red and a green light, and a white strobe between them.
float3
airplane(float2 p, float U, float W, float H, uint ts, float fr) {
    if (PLANE_CHANCE <= 0.0) return float3(0.0);
    uint slot = fast_slot(PLANE_SLOT, 70.0);
    uint h = hash2(ts / slot, 31337u);
    if (rnd(h, 0u) > fast_chance(PLANE_CHANCE)) return float3(0.0);

    float dur = 40.0 + 30.0 * rnd(h, 1u);
    float t0 = rnd(h, 2u) * max(float(slot) - dur, 0.0);
    float lt = float(ts % slot) + fr - t0;
    if (lt < 0.0 || lt > dur) return float3(0.0);

    float u = lt / dur;
    float flip = rnd(h, 3u) < 0.5 ? 1.0 : 0.0;
    float x = lerp(lerp(-0.05, 1.05, u), lerp(1.05, -0.05, u), flip) * W;
    float y = H * (0.50 + 0.38 * rnd(h, 4u)) + (u - 0.5) * H * 0.10 * (rnd(h, 5u) * 2.0 - 1.0);

    // Offset from the plane in scene pixels.
    float2 g = floor(p / U) - floor(float2(x, y) / U);
    float3 c = float3(0.0);
    if (g.y == 0.0) {
        if (g.x == -2.0) c = float3(1.0, 0.10, 0.10) * 0.7;
        if (g.x == 2.0) c = float3(0.10, 1.0, 0.25) * 0.6;
        if (g.x == 0.0) c = float3(1.0) * step(frac(lt * 0.8), 0.12);
    }
    return c;
}

float2
ufo_waypoint(uint h, uint k, float W, float H) {
    return float2(W * (0.10 + 0.80 * rnd(h, 10u + k)), H * (0.42 + 0.43 * rnd(h, 20u + k)));
}

// The pixels of a small saucer. g is the offset from its centre in scene
// pixels, lt is a clock for the running lights.
float3
saucer(float2 g, float lt) {
    int gx = int(g.x);
    int gy = int(g.y);
    float3 c = float3(0.0);
    if (gy == 2 && abs(gx) <= 1) c = float3(0.70, 1.0, 0.90);        // top of the dome
    if (gy == 1 && abs(gx) <= 2) c = float3(0.55, 0.90, 0.80);       // dome
    if (gy == 0 && abs(gx) <= 4) c = float3(0.65, 0.72, 0.80);       // hull
    if (gy == -1 && abs(gx) <= 3) c = float3(0.40, 0.45, 0.55);      // underside
    // Three lights on the hull, one of them bright at a time, running around.
    if (gy == 0 && (gx == -3 || gx == 0 || gx == 3)) {
        int lit = int(lt * 5.0) % 3;
        int me = (gx + 3) / 3;
        c = (lit == me) ? float3(1.0, 0.85, 0.30) : float3(0.30, 0.25, 0.10);
    }
    return c;
}

// A small flying saucer. It darts to a spot, hovers, darts again, and fades away.
float3
ufo(float2 p, float U, float W, float H, uint ts, float fr) {
    if (UFO_CHANCE <= 0.0) return float3(0.0);
    uint slot = fast_slot(UFO_SLOT, 10.0);
    uint h = hash2(ts / slot, 777u);
    if (rnd(h, 0u) > fast_chance(UFO_CHANCE)) return float3(0.0);

    float dur = 10.0;
    float t0 = rnd(h, 1u) * max(float(slot) - dur, 0.0);
    float lt = float(ts % slot) + fr - t0;
    if (lt < 0.0 || lt > dur) return float3(0.0);

    // Four waypoints, three hops. Each hop is a quick dart and then a hover.
    float seg = lt / (dur / 3.0);
    uint i = uint(min(int(seg), 2));
    float u = seg - float(i);
    float2 pos = lerp(ufo_waypoint(h, i, W, H), ufo_waypoint(h, i + 1u, W, H), smoothstep(0.0, 0.35, u));
    pos.y += sin(lt * 7.0) * 1.5 * U;

    float vis = smoothstep(0.0, 0.6, lt) * (1.0 - smoothstep(dur - 0.6, dur, lt));

    float2 g = floor(p / U) - floor(pos / U);
    return saucer(g, lt) * vis;
}

// ---------------------------------------------------------------------------
// Skyline
// ---------------------------------------------------------------------------

struct LayerResult {
    bool inside;   // the pixel is inside a building of this layer
    float3 light;  // lit window color if so
    float3 flash;  // blinking tower light
};

LayerResult
eval_layer(int layer, float2 p, float U, float H, uint ts, float fr, float tsec, float growth, float beacon_on, float low_first) {
    LayerResult r;
    r.inside = false;
    r.light = float3(0.0);
    r.flash = float3(0.0);

    float slot_w = LAYER_SLOT[layer] * U;
    float x = p.x + floor(tsec * LAYER_PAN[layer] * PAN_SPEED * U);
    float slot_f = floor(x / slot_w);
    uint slot = uint(int(slot_f));
    uint bh = hash3(slot, uint(layer), 77u);

    // Some slots stay empty, which gives the skyline its gaps.
    bool beacon = (layer == 0) && (slot % max(BEACON_EVERY, 1u) == 0u);
    if (!beacon && rnd(bh, 1u) < 0.12) return r;

    float w = floor(slot_w * (0.55 + 0.40 * rnd(bh, 2u)) / U) * U;
    float off = floor(rnd(bh, 3u) * (slot_w - w) / U) * U;
    float xl = x - slot_f * slot_w - off;   // x inside the building

    float rh = rnd(bh, 4u);
    bool tower = beacon || rnd(bh, 5u) < 0.06;
    float max_h = BUILDING_MAX * H * LAYER_HEIGHT[layer];
    float frac_h = tower ? (0.75 + 0.25 * rh) : (rh * rh * 0.8);
    float hgt = floor(max(8.0 * U, frac_h * max_h) / U) * U;

    float yl = p.y;   // the ground is the bottom of the window

    if (xl >= 0.0 && xl < w && yl < hgt) {
        r.inside = true;

        // Windows: a grid of 2x2 scene pixel windows below the roof.
        float style = floor(rnd(bh, 7u) * 3.0);
        float col_pitch = (3.0 + style) * U;
        float row_pitch = 4.0 * U;
        float mx = xl - 2.0 * U;
        float my = (hgt - 3.0 * U) - yl;
        if (mx >= 0.0 && my >= 0.0) {
            float wx = floor(mx / col_pitch);
            float wy = floor(my / row_pitch);
            float lx = mx - wx * col_pitch;
            float ly = my - wy * row_pitch;
            if (lx < 2.0 * U && ly < 2.0 * U && 4.0 * U + wx * col_pitch <= w) {
                uint wh = hash3(uint(int(wx)), uint(int(wy)), bh);
                if (rnd(wh, 0u) < WINDOW_DENSITY) {
                    Cycle c = cycle_of(wh, ts, fr, 10u, 50u);
                    uint hn = hash2(wh, c.n);
                    if (rnd(hn, 0u) < 0.80) {
                        float a = rnd(hn, 1u) * 0.5;
                        float b = min(a + 0.35 + rnd(hn, 2u) * 0.40, 1.0);
                        float e = envelope(c.u, a, b, 0.8, c.period);
                        // The low windows come first, so at the start a few lights near the ground
                        // are hard to tell from stars, and the skyline grows upwards from there.
                        float hf = saturate(yl / (BUILDING_MAX * H));
                        float bias = WINDOW_LOW_FIRST * low_first;
                        float thr = lerp(rnd(wh, 9u), hf, bias);
                        float join = saturate((growth - thr * (1.0 - 1.0 / WINDOW_JOIN_SOFTNESS)) * WINDOW_JOIN_SOFTNESS);
                        // Late in the night some of the windows go out, one by one, towards dawn.
                        float out_at = lerp(0.50, 0.92, rnd(wh, 11u));
                        float gone = rnd(wh, 12u) < 0.75 ? smoothstep(out_at, out_at + 0.008, g_round_ph) : 0.0;
                        r.light = WINDOW_COLOR * (e * LAYER_LIGHT[layer] * join * (1.0 - gone));
                    }
                }
            }
        }
    }

    // The blinking red light above the roof of the beacon building.
    if (SHOW_FLASHER && beacon) {
        float d = length(float2(xl - 0.5 * w, yl - hgt - 1.0 * U));
        float blink = step(0.5, frac((float(ts % 17u) + fr) / 1.7 + rnd(bh, 8u)));
        // beacon_on is decided in scene(): it lights up once the windows are nearly
        // all lit, and goes out after the windows, shortly before the stars.
        r.flash = FLASHER_COLOR * (blink * beacon_on * (1.0 - smoothstep(1.4 * U, 2.8 * U, d)));
    }

    return r;
}

// ---------------------------------------------------------------------------
// Sky events: aurora, rain, fireworks
// ---------------------------------------------------------------------------

// A visitor that may turn up in a time slot, see make_event().
struct Event {
    bool active;   // is it on right now
    float lt;      // seconds since it started
    float dur;     // how long it lasts
    uint h;        // hash that decides its details
};

// Time is cut into slots of slot_s seconds. In each slot there is a chance that
// the event happens, at a random time inside the slot, for dur_min plus up to
// dur_span seconds.
Event
make_event(uint ts, float fr, uint slot_s, float chance, float dur_min, float dur_span, uint salt) {
    Event e;
    e.active = false;
    e.lt = 0.0;
    e.dur = 1.0;
    e.h = 0u;
    if (chance <= 0.0) return e;
    uint slot = fast_slot(slot_s, dur_min + dur_span);
    uint h = hash2(ts / slot, salt);
    if (rnd(h, 0u) > fast_chance(chance)) return e;
    float dur = min(dur_min + dur_span * rnd(h, 1u), float(slot));
    float t0 = rnd(h, 2u) * max(float(slot) - dur, 0.0);
    float lt = float(ts % slot) + fr - t0;
    e.active = lt >= 0.0 && lt <= dur;
    e.lt = lt;
    e.dur = dur;
    e.h = h;
    return e;
}

// Fades in and out over the given number of seconds.
float
event_env(Event e, float fade) {
    return smoothstep(0.0, fade, e.lt) * (1.0 - smoothstep(e.dur - fade, e.dur, e.lt));
}

// Smooth 1D noise in [0, 1].
float
vnoise(float x, uint seed) {
    float i = floor(x);
    float f = x - i;
    f = f * f * (3.0 - 2.0 * f);
    uint a = uint(int(i));
    return lerp(rnd(hash2(a, seed)), rnd(hash2(a + 1u, seed)), f);
}

// Curtains of green light that turn violet higher up, swaying slowly.
float3
aurora(float2 p, float H, float U, float lt, float env, uint h) {
    float x = p.x / U;
    float off = rnd(h, 5u) * 100.0;
    float n1 = vnoise(x / 90.0 + lt * AURORA_SWAY * 0.09 + off, 11u);
    float n2 = vnoise(x / 40.0 - lt * AURORA_SWAY * 0.14 + off, 12u);
    float base = H * (0.52 + 0.20 * (0.6 * n1 + 0.4 * n2));   // lower edge of the curtain
    float dy = (p.y - base) / H;
    if (dy < 0.0 || dy > 0.5) return float3(0.0);
    float ray = 0.45 + 0.55 * vnoise(x / 3.0 + lt * 0.6 + off, 13u);   // vertical streaks
    float prof = smoothstep(0.0, 0.015, dy) * exp(-dy * 9.0);
    float3 col = dy < 0.12 ? lerp(AURORA_LOW, AURORA_MID, smoothstep(0.02, 0.12, dy))
                           : lerp(AURORA_MID, AURORA_HIGH, smoothstep(0.12, 0.32, dy));
    // Ripples of brightness that travel along the curtain, and a slow breathing.
    float ripple = 0.65 + 0.35 * sin(x * 0.06 - lt * AURORA_SWAY * 0.9 + off);
    float breath = 0.80 + 0.20 * sin(lt * AURORA_SWAY * 0.35 + off);
    return col * (prof * ray * ripple * breath * env * AURORA_BRIGHTNESS);
}

// Thunder: while it rains the sky now and then lights up softly behind the
// clouds, a quick flash and a weaker flicker after it. No bolt is drawn. Only
// the sky is lit, so the buildings stay dark against it.
float3
thunder(float2 p, float W, float H, uint ts, float fr, float env) {
    uint slot = ts / THUNDER_SLOT;
    uint h = hash2(slot, 7070u);
    if (rnd(h, 0u) > 0.55) return float3(0.0);
    float local = float(ts % THUNDER_SLOT) + fr;
    float dt = local - (0.3 + 3.5 * rnd(h, 1u));
    if (dt < 0.0) return float3(0.0);
    float pulse = exp(-dt * 6.0) + (dt > 0.25 ? 0.8 * exp(-(dt - 0.25) * 8.0) : 0.0);
    float cx = rnd(h, 3u) * W;
    float across = exp(-pow((p.x - cx) / (0.55 * W), 2.0));
    float up = lerp(0.55, 1.0, saturate(p.y / H));
    float cloud = 0.75 + 0.25 * vnoise(p.x / 90.0 + float(slot % 97u), 7071u);
    return THUNDER_COLOR * (THUNDER_BRIGHTNESS * pulse * across * up * cloud * env);
}

// Rain: thin slanted streaks falling over the whole window.
float3
rain(float2 p, float U, float H, float lt, float env) {
    float colw = 3.0 * U;
    float2 q = float2(p.x + p.y * RAIN_SLANT, p.y);
    float cx = floor(q.x / colw);
    float3 acc = float3(0.0);
    for (uint layer = 0u; layer < 2u; layer++) {
        uint hc = hash3(uint(int(cx)), layer, 5150u);
        if (rnd(hc, 0u) > RAIN_DENSITY) continue;
        float speed = (240.0 + 260.0 * rnd(hc, 1u)) * U;
        float len = (7.0 + 9.0 * rnd(hc, 2u)) * U;
        float cyc = H + len;
        float head = cyc - frac((lt * speed + rnd(hc, 3u) * cyc) / cyc) * cyc;
        float k = (q.y - head) / len;
        if (k < 0.0 || k > 1.0) continue;
        // One pixel wide inside its column.
        float ox = floor((q.x - cx * colw) / U);
        if (ox != floor(rnd(hc, 4u) * 3.0)) continue;
        acc += RAIN_COLOR * ((1.0 - k) * 0.55);
    }
    return acc * env;
}

// The lowest height (fraction of the window) something may fly at in this scene.
float
scene_floor() {
    if (g_scene == 2) return SEA_HORIZON + 0.04;   // keep clear of the water
    if (g_scene == 4) return 0.30;                 // above the far skyline
    if (g_scene == 1) return 0.38;                 // above the hills
    if (g_scene == 3) return 0.47;                 // above the peaks
    return FLY_MIN;
}

// Maps a height written for the city onto this scene: the low end is lifted to the
// scene's floor, the top stays where it is.
float
fly_y(float v) {
    float fl = scene_floor();
    return fl + (v - FLY_MIN) / (FLY_TOP - FLY_MIN) * (FLY_TOP - fl);
}

// A show of fireworks far away: a new burst every 3 seconds, each one a ring of
// sparks that spreads, sags and fades.
float3
burst(float2 p, float U, float W, float H, float age, uint hb, float bigp) {
    // Most are ordinary shells that burst low; now and then a big one goes off
    // higher, wider and slower, and lights up the sky around it for a moment.
    bool big = rnd(hb, 5u) < bigp;
    float life = big ? 2.9 : 2.2;
    if (age < 0.0 || age > life) return float3(0.0);
    if (g_scene == 3) {
        // In the mountains the shells go off in a town far below: no sparks can be seen, only a
        // soft flash of colour on the sky just above the ridges.
        float3 colg = FIREWORK_COLORS[hb % 4u];
        float cxg = W * (0.10 + 0.80 * rnd(hb, 0u));
        float2 dg = float2((p.x - cxg) / (0.16 * W * (big ? 1.5 : 1.0)), (p.y - 0.30 * H) / (0.24 * H * (big ? 1.4 : 1.0)));
        float flash = smoothstep(0.0, 0.1, age) * exp(-age * (big ? 1.4 : 2.6));
        return colg * (exp(-dot(dg, dg) * 1.5) * flash * (big ? 0.16 : 0.10));
    }
    float cy = big ? fly_y(lerp(FIREWORK_BIG_Y_MIN, FIREWORK_BIG_Y_MAX, rnd(hb, 1u)))
                   : fly_y(lerp(FIREWORK_Y_MIN, FIREWORK_Y_MAX, rnd(hb, 1u)));
    float2 c = float2(W * (0.10 + 0.80 * rnd(hb, 0u)), H * cy);
    float R = big ? 26.0 + 8.0 * rnd(hb, 2u) : 8.0 + 6.0 * rnd(hb, 2u);   // final radius in scene pixels
    if (length(p - c) > (R * 1.8 + 12.0) * U * 1.2) return float3(0.0);

    float3 col = FIREWORK_COLORS[hb % 4u];
    float r = R * (1.0 - exp(-age * (big ? 2.4 : 3.2)));
    float fall = (big ? 3.0 : 2.0) * age * age;
    float fade = pow(saturate(1.0 - age / life), 1.5);
    float2 g = floor(p / U);
    float2 c0 = floor(c / U);
    float3 acc = float3(0.0);
    if (big) {
        float glow = 0.07 * pow(saturate(1.0 - age / life), 2.0) * (1.0 - smoothstep(0.0, R * 1.8, length(g - c0)));
        acc += col * glow;
    }
    uint nsp = big ? 72u : 36u;
    for (uint s = 0u; s < nsp; s++) {
        float a = 6.2831853 * (float(s) + 0.4 * rnd(hb, 10u + s)) / float(nsp);
        float rr = r * (0.40 + 0.60 * rnd(hb, 100u + s));   // sparks at different distances, like a ball
        float2 dir = float2(cos(a), sin(a));
        // The spark itself, and two dimmer pixels behind it as its trail.
        for (uint tr = 0u; tr < 3u; tr++) {
            float back = 1.0 - 0.10 * float(tr);
            float2 sp = floor(c0 + dir * (rr * back) + float2(0.0, -fall * back * back));
            if (all(g == sp)) acc += col * (fade * (1.0 - 0.35 * float(tr)));
        }
    }
    // A short white flash where it goes off.
    if (age < 0.12 && all(g == c0)) acc += float3(1.0);
    return acc;
}

// A big shell. age counts from the launch: first a bright point climbs from behind the
// skyline, wobbling a little, with a trail that cools from white to orange; then it opens into
// a ball of streaks. Three kinds: a plain chrysanthemum, one with two colours, and a golden
// willow whose streaks hang and sag for a long time. sc scales the size (1 = about a fifth of
// the window height across). In the mountains the town is out of sight: only a flash remains.
static const float3 GRAND_COLORS[6] = {
    float3(1.00, 0.78, 0.30), float3(1.00, 0.35, 0.40), float3(0.35, 0.90, 1.00),
    float3(0.50, 1.00, 0.55), float3(0.80, 0.50, 1.00), float3(1.00, 0.55, 0.22) };

float3
burst_grand(float2 p, float U, float W, float H, float age, uint hb, float sc) {
    if (age < 0.0 || age > GRAND_RISE + GRAND_LIFE) return float3(0.0);
    if (g_scene == 3) return burst(p, U, W, H, age - GRAND_RISE, hb, 0.4);
    float cx = W * (0.12 + 0.76 * rnd(hb, 0u));
    float cy = H * fly_y(lerp(0.46, 0.66, rnd(hb, 1u)));
    float2 g = floor(p / U);
    float3 acc = float3(0.0);

    if (age < GRAND_RISE) {
        // The climb. It starts behind the skyline and slows as it goes.
        float y0 = H * (g_scene == 2 ? SEA_HORIZON + 0.005 : max(0.10, scene_floor() - 0.12));
        if (abs(p.x - cx) > 6.0 * U || p.y < y0 - U || p.y > cy + U) return float3(0.0);
        float tau = age / GRAND_RISE;
        for (int i = 0; i < 12; i++) {
            float t2 = tau - float(i) * 0.028;
            if (t2 < 0.0) break;
            float e = 1.0 - (1.0 - t2) * (1.0 - t2);
            float2 pos = float2(cx + sin(t2 * 17.0 + float(hb % 7u)) * 1.6 * U, lerp(y0, cy, e));
            if (all(g == floor(pos / U))) {
                float k = float(i) / 12.0;
                float3 hot = lerp(float3(1.0, 0.95, 0.80), float3(1.0, 0.55, 0.20), saturate(k * 1.6));
                acc = max(acc, hot * ((1.0 - k) * (1.0 - k) * (0.55 + 0.45 * (1.0 - tau))));
            }
        }
        return acc;
    }

    float ba = age - GRAND_RISE;
    float kind = rnd(hb, 6u);
    bool willow = kind > 0.78;
    bool two = kind > 0.45 && !willow;
    float life = willow ? GRAND_LIFE : GRAND_LIFE * 0.8;
    if (ba > life) return float3(0.0);
    float Rmax = sc * H * (0.10 + 0.07 * rnd(hb, 2u)) / U;      // in scene pixels
    float2 c0 = floor(float2(cx, cy) / U) + 0.5;
    float2 d = g + 0.5 - c0;
    float dist = length(d);
    if (dist > Rmax * 2.3) return float3(0.0);

    float3 col = willow ? GRAND_COLORS[0] : GRAND_COLORS[hash2(hb, 3u) % 6u];
    float3 col2 = GRAND_COLORS[hash2(hb, 4u) % 6u];
    float fadeb = pow(saturate(1.0 - ba / life), 1.3);
    // A faint glow of the shell's colour over the sky around it.
    acc += col * (0.10 * fadeb * fadeb * (1.0 - smoothstep(0.0, Rmax * 2.2, dist)));
    // A white flash where it opens.
    if (ba < 0.18) acc += float3(1.0) * (exp(-dot(d, d) / (Rmax * Rmax * 0.012 + 1.0)) * (1.0 - ba / 0.18));

    float r = Rmax * (1.0 - exp(-ba * (willow ? 2.0 : 2.8)));
    float fall = (willow ? 16.0 : 5.0) * ba * ba * sc;
    float2 dd = d + float2(0.0, fall);                 // undo the sag, to find the streak
    float step_a = 6.2831853 / float(GRAND_SPARKS);
    int s0 = int(floor(atan2(dd.y, dd.x) / step_a + 0.5));
    float tailv = (willow ? 0.55 : 0.30) * Rmax * exp(-ba * (willow ? 0.7 : 1.4)) + 2.0;
    float ntw = floor(ba * 14.0);
    for (int k = -2; k <= 2; k++) {
        int s = s0 + k;
        uint sm = uint((s % int(GRAND_SPARKS) + int(GRAND_SPARKS)) % int(GRAND_SPARKS));
        float a = (float(s) + 0.4 * (rnd(hb, 10u + sm) - 0.5)) * step_a;
        float rr = r * (0.55 + 0.45 * rnd(hb, 300u + sm));
        float2 dir = float2(cos(a), sin(a));
        float2 head = dir * rr;
        float2 tail = dir * max(rr - tailv * (0.5 + 0.5 * rnd(hb, 600u + sm)), 0.0) + float2(0.0, willow ? 0.20 * fall : 0.0);
        float2 sg = head - tail;
        float hh = saturate(dot(dd - tail, sg) / max(dot(sg, sg), 0.001));
        float dl = length(dd - tail - sg * hh);
        float cov = 1.0 - smoothstep(0.45, 0.95, dl);
        if (cov <= 0.0) continue;
        float tw = lerp(1.0, 0.55 + 0.45 * rnd(hash2(hb, sm), uint(ntw) + 77u), saturate(ba / life * 1.5));
        float3 cc = (two && sm % 3u == 0u) ? col2 : col;
        acc = max(acc, cc * (cov * (0.25 + 0.75 * hh) * fadeb * tw));
    }
    return acc;
}

float3
fireworks(float2 p, float U, float W, float H, float lt, uint h) {
    float interval = 3.0;
    float k = floor(lt / interval);
    if (k > 11.0) return float3(0.0);   // the last shell must finish before the show ends at 40 s
    float age = lt - k * interval;
    return burst(p, U, W, H, age, hash2(h, uint(k) + 100u), BIG_FIREWORK_CHANCE);
}

// New Year: a big shell every 0.9 seconds, so several are in the sky at once.
// The pattern repeats every hour, and 3600 is a whole number of 0.9 s steps,
// so the join cannot be seen.
float3
new_year_fireworks(float2 p, float U, float W, float H, uint ts, float fr) {
    float interval = 0.9;
    float tt = float(ts % 3600u) + fr;
    float k0 = floor(tt / interval);
    float3 acc = float3(0.0);
    for (int j = 0; j < 6; j++) {
        float k = k0 - float(j);
        float age = tt - k * interval;
        uint n = uint(k + 4000.0) % 4000u;
        acc += burst_grand(p, U, W, H, age, hash2(0x4E59u, n + 100u), 0.85);
    }
    return acc;
}

// The moon. ph is how far the round has got (0 to 1), the moon drifts across
// the sky as it grows. vis fades it in and out together with the stars.
float
moon_phase(uint round_n) {
    if (SEASON == 4) return 0.42;   // Tanabata falls on the 7th day of the old calendar: a half moon
    return MOON_PHASE >= 0.0 ? MOON_PHASE : 0.15 + 0.85 * rnd(hash2(round_n, 2024u));
}

// Where the moon is, in pixels: high on the left at the start of the round, sinking
// slowly down a slanted line to the right, easing as it nears the skyline.
// Where the moon ends up when the round turns to dawn, as a fraction of the window height:
// on the ridge in the mountains and the countryside, on the horizon at sea, low between the
// buildings in the city and on the highway.
float
moon_end_y() {
    if (g_scene == 3) return MOON_END_MOUNTAINS;
    if (g_scene == 1) return MOON_END_COUNTRY;
    if (g_scene == 2) return SEA_HORIZON;
    return MOON_Y_LOW;
}

float2
moon_centre(float W, float H, float ph, uint round_n, float rise, float set) {
    float t = saturate(ph / FADE_START);
    float e = lerp(t, sin(1.5707963 * t), 0.5);
    return float2(lerp(0.20, 0.80, t) * W, lerp(MOON_Y_HIGH, moon_end_y(), e) * H);
}

float
moon_radius() {
    if (SEASON == 3) return MOON_RADIUS_HEART;
    if (SEASON == 1) return MOON_RADIUS_XMAS;
    return SEASON == 7 ? MOON_RADIUS_HALLOWEEN : MOON_RADIUS;
}

float3
moon_colour() {
    if (SEASON == 7) return float3(1.00, 0.62, 0.30);   // an orange Halloween moon
    if (SEASON == 3) return float3(0.82, 0.87, 0.97);   // a silver heart
    if (SEASON == 1) return float3(0.80, 0.89, 1.00);   // a cold, pale blue-white winter moon
    return MOON_COLOR;
}

// Where the edge between light and dark lies at height yr (in radii) for a moon that is c full
// (1 = full, 0 = half, -1 = new): half of an ellipse, as on a ball lit from the side, but tilted
// a little and not quite smooth, because the real edge runs over mountains and craters. A full
// moon has none of that.
float
moon_edge(float yr, float c, float R) {
    float flat = 1.0 - c * c;
    float xt = R * c * sqrt(saturate(1.0 - yr * yr));
    xt += R * flat * (0.12 * yr + 0.022 * (sin(yr * 9.0 + 1.3) + 0.3 * sin(yr * 21.0 + 0.4)));
    return xt;
}

// How much of a cell of the moon's disk is lit. g is the cell's offset from the centre in cells, R
// the radius and ph how full the moon is (1 = full, about 0.5 = half, near 0 = a thin crescent).
// The lit side is the left one.
float
moon_lit(float2 g, float R, float ph) {
    float c = 2.0 * ph - 1.0;
    float xt = moon_edge(g.y / R, c, R);
    float soft = 1.0 + 2.0 * (1.0 - c * c);   // the edge between light and dark is soft, most of all near half
    return saturate((xt - g.x) / soft + 0.5);
}

// How much the stars around the moon are washed out: 0 = untouched, 1 = gone. The dark part of
// the moon hides the stars only half as much as the lit part, so that a crescent does not look
// like a filled-in disk.
float
moon_wash(float2 p, float U, float2 c, float R, float strength, float ph) {
    float2 g = floor(p / U) + 0.5 - c / U;
    float dist = length(g);
    float body = strength > 0.0 ? saturate(R - dist + 0.5) * lerp(0.5, 1.0, moon_lit(g, R, ph)) : 0.0;
    return max(body, strength * (1.0 - smoothstep(R * 1.2, R * 4.5, dist)));
}

// How damp the world is after rain: 0 while it is raining hard, up to 1 as the rain thins
// and just after, and back to 0 over RAIN_AFTER seconds. s is the time since the rain ended
// (negative while it is still falling); the event of the previous slot is looked at too.
float
rain_glow(uint ts, float fr, Event e0) {
    float s = 1.0e6;
    bool has = e0.h != 0u;
    if (has && e0.lt > e0.dur) s = e0.lt - e0.dur;
    else if (has && e0.lt >= 0.0) s = e0.lt - e0.dur;   // still falling
    else {
        uint slot = fast_slot(RAIN_SLOT, 200.0);
        if (ts >= slot) {
            Event ep = make_event(ts - slot, fr, RAIN_SLOT, RAIN_CHANCE, 90.0, 110.0, 5150u);
            if (ep.h != 0u) s = ep.lt + float(slot) - ep.dur;
        }
    }
    return smoothstep(-10.0, 2.0, s) * (1.0 - smoothstep(4.0, RAIN_AFTER, s));
}

// The twilight after the moon has set: stars stay, a thin warm band on the horizon with a blue-violet
// haze above it, stronger on the left (the east, opposite to where the moon went down).
// Each scene has its own colours. It is only a faint glow, so text stays readable.
float3
dawn_glow(float2 p, float W, float H, float k, float dg) {
    // Twilight before sunrise: the stars stay, the sky keeps its dark blue, and only a thin warm
    // band of dull peach lies on the horizon, with a soft blue-violet haze above it.
    float3 low, high;
    if (g_scene == 1)      { low = float3(0.95, 0.62, 0.42); high = float3(0.30, 0.42, 0.75); }
    else if (g_scene == 2) { low = float3(0.95, 0.55, 0.50); high = float3(0.25, 0.38, 0.72); }
    else if (g_scene == 3) { low = float3(0.95, 0.65, 0.38); high = float3(0.28, 0.38, 0.72); }
    else if (g_scene == 4) { low = float3(0.90, 0.48, 0.38); high = float3(0.28, 0.34, 0.68); }
    else                   { low = float3(0.95, 0.52, 0.40); high = float3(0.28, 0.38, 0.74); }
    float y = p.y / H;
    float hz = moon_end_y();
    float yh = max(y - hz, 0.0);
    float xs = (p.x / W - 0.18) / 0.55;
    float side = 0.55 + 0.45 * exp(-xs * xs);
    float amp = DAWN_BRIGHTNESS * k * 0.5 * side;
    // The blue comes first and fills the lower sky, getting a little lighter towards the horizon.
    float3 acc = high * (amp * 0.55 * exp(-yh / 0.30) * smoothstep(-0.2, 0.3, dg));
    // A haze of violet above the warm band.
    float vb = (yh - 0.10) / 0.16;
    acc += float3(0.42, 0.33, 0.76) * (amp * 0.50 * exp(-vb * vb) * smoothstep(0.0, 0.5, dg));
    // The warm band: thin, on the horizon, and it only shows in the second half.
    acc += low * (amp * 0.95 * exp(-yh / 0.028) * smoothstep(0.20, 0.70, dg));
    // Thin cloud over it, lit along the edges with a trace of violet.
    float streaks = 0.0;
    for (int i = 0; i < 4; i++) {
        float ri = rnd(hash2(g_round_n, 6900u + uint(i)));
        float yc = hz + 0.07 + 0.075 * float(i) + 0.02 * ri + 0.012 * sin(p.x / W * (5.0 + 2.0 * ri) + float(i) * 2.1);
        float th = 0.04 + 0.012 * float(i);
        float xn = p.x / (W * 0.55) + float(i) * 3.1 + dg * 0.25;
        float brk = smoothstep(0.30, 0.65, vnoise(xn, 6910u + uint(i)));
        streaks += exp(-pow((p.y / H - yc) / th, 2.0)) * brk * (0.7 + 0.3 * ri);
    }
    float pu = smoothstep(0.25, 0.65, dg) * (1.0 - smoothstep(0.80, 1.0, dg));
    acc += float3(0.60, 0.42, 0.85) * (amp * 0.30 * saturate(streaks) * pu);
    return acc;
}

// The moon seen through damp air or thin cloud: a soft, wide halo.
float3
moon_veil(float2 p, float U, float2 c, float R, float k) {
    if (k <= 0.0) return float3(0.0);
    float d = length(p / U - c / U) / R;
    float h = 0.6 * exp(-d * d / 4.0) + 0.4 * exp(-d * d / 25.0);
    return float3(0.74, 0.82, 1.0) * (0.20 * k * h);
}

// Damp, glowing air near the ground after rain: drifting mist in cool and warm tints.
float3
wet_mist(float2 p, float U, float W, float H, float tt, float k) {
    if (k <= 0.0) return float3(0.0);
    float y = p.y / H;
    float band = 1.0 - smoothstep(0.0, 0.40, y);
    float x = p.x / (U * 30.0);
    float n1 = vnoise(x + tt * 0.03, 8801u);
    float n2 = vnoise(x * 0.5 - tt * 0.02 + 17.0, 8802u);
    float3 col = lerp(float3(0.30, 0.42, 0.75), float3(1.0, 0.62, 0.35), smoothstep(0.45, 0.8, n2));
    return col * (0.07 * k * band * (0.4 + 0.6 * n1));
}

// The carved face of the Halloween pumpkin moon. u is the position on the moon, in units of its
// radius, up is positive. 1 where the face is cut out (dark), 0 elsewhere. The mouth chatters.
float
pumpkin_cut(float2 u, float tt) {
    float cut = 0.0;
    // Two triangular eyes.
    float ex = abs(u.x) - 0.36;
    if (u.y > 0.12 && u.y < 0.56 && abs(ex) < 0.20 * (1.0 - (u.y - 0.12) / 0.44)) cut = 1.0;
    // A jagged mouth that opens and shuts.
    float mo = 0.05 + 0.20 * abs(sin(tt * 8.37758));
    float zig = abs(frac(u.x * 3.2) * 2.0 - 1.0);
    float ytop = -0.22 + 0.07 * zig;
    float ybot = -0.38 - mo + 0.12 * (1.0 - zig);
    if (abs(u.x) < 0.66 && u.y < ytop && u.y > ybot) cut = 1.0;
    return cut;
}

// The moon of the 14th of February: a silver heart that turns slowly about its vertical axis,
// like a coin spinning on its edge. g is the offset from its centre in scene pixels.
// How far inside the heart a point is: 0 on the edge, rising to about 1 in the middle, like the
// height of a plump cushion. u is the position in units of the heart's size.
float
heart_depth(float2 u) {
    float a = u.x * u.x + u.y * u.y - 1.0;
    float f = a * a * a - u.x * u.x * u.y * u.y * u.y;
    return pow(saturate(-f), 0.33);
}

// Is this point inside the plump heart? The heart has thickness: its surface rises from the edge to
// the middle on both sides, so it is a solid cushion, not a flat cut-out. x, y: the position
// across the heart, z: through it, all in units of its size.
float
heart_inside(float3 q, float thick) {
    float h = heart_depth(q.xy);
    return h > 0.0 ? thick * h - abs(q.z) : -1.0;
}

float3
heart_moon(float2 g, float R, float tt) {
    float th = tt * 0.785398;                     // one turn in 8 s
    float cs = cos(th);
    float sn = sin(th);
    float2 uv = g / (R * 0.95);
    uv.y += 0.15;
    const float THICK = 0.55;
    // Look through the turned heart, from the front, to the first point that is inside it.
    float zs = 1.6;
    float zprev = 1.6;
    bool found = false;
    for (int i = 0; i < 40; i++) {
        zs = 1.6 - 3.2 * float(i) / 39.0;
        float3 q = float3(uv.x * cs - zs * sn, uv.y, uv.x * sn + zs * cs);
        if (heart_inside(q, THICK) > 0.0) { found = true; break; }
        zprev = zs;
    }
    if (!found) return moon_colour() * (0.10 * (1.0 - smoothstep(R, R * 2.4, length(g))));
    // Find the surface between the last step outside and the first inside.
    float zlo = zs;       // inside
    float zhi = zprev;    // outside
    for (int k = 0; k < 5; k++) {
        float zm = 0.5 * (zlo + zhi);
        float3 q = float3(uv.x * cs - zm * sn, uv.y, uv.x * sn + zm * cs);
        if (heart_inside(q, THICK) > 0.0) zlo = zm; else zhi = zm;
    }
    float3 hp = float3(uv.x * cs - zlo * sn, uv.y, uv.x * sn + zlo * cs);
    // The normal is the way the thickness falls away, turned back to the screen.
    const float E = 0.02;
    float h0 = heart_depth(hp.xy);
    float hx = heart_depth(hp.xy + float2(E, 0.0)) - heart_depth(hp.xy - float2(E, 0.0));
    float hy = heart_depth(hp.xy + float2(0.0, E)) - heart_depth(hp.xy - float2(0.0, E));
    float3 nh = normalize(float3(-THICK * hx / (2.0 * E), -THICK * hy / (2.0 * E), hp.z >= 0.0 ? 1.0 : -1.0));
    float3 n = float3(nh.x * cs + nh.z * sn, nh.y, -nh.x * sn + nh.z * cs);
    float3 L = normalize(float3(-0.45, 0.60, 0.70));
    float diff = saturate(dot(n, L));
    float spec = pow(saturate(dot(n, normalize(L + float3(0.0, 0.0, 1.0)))), 24.0);
    float sky = 0.5 + 0.5 * n.y;                  // silver picks up the sky above it
    float lit = 0.25 + 0.55 * diff + 0.20 * sky;
    return moon_colour() * lit + float3(1.0) * (0.8 * spec);
}

// The face of the moon: dark seas, a few craters and a slightly darker rim, so that it reads as a
// ball and not as a flat disk. g is in moon radii from the centre. A small moon gets fewer, wider
// marks and a gentler rim; the colour is never changed, the marks only take light away.
float
moon_surface(float2 g, float R) {
    bool small = R < 18.0;
    float k = small ? 2.0 : 1.0;                      // how much wider the seas are
    float r2 = dot(g, g);
    float limb = small ? 0.92 + 0.08 * sqrt(saturate(1.0 - r2)) : 0.80 + 0.20 * sqrt(saturate(1.0 - r2));
    float sea = 0.0;
    sea += 0.20 * exp(-dot(g - float2(-0.30, 0.38), g - float2(-0.30, 0.38)) / (0.050 * k));
    sea += 0.17 * exp(-dot(g - float2(-0.05, 0.22), g - float2(-0.05, 0.22)) / (0.035 * k));
    sea += 0.15 * exp(-dot(g - float2(0.22, 0.30), g - float2(0.22, 0.30)) / (0.030 * k));
    sea += 0.14 * exp(-dot(g - float2(-0.38, 0.05), g - float2(-0.38, 0.05)) / (0.045 * k));
    sea += 0.12 * exp(-dot(g - float2(0.05, -0.05), g - float2(0.05, -0.05)) / (0.030 * k));
    sea += 0.10 * exp(-dot(g - float2(0.40, 0.00), g - float2(0.40, 0.00)) / (0.025 * k));
    float crater = 0.0;
    if (!small) {
        crater += 0.14 * exp(-dot(g - float2(0.15, -0.45), g - float2(0.15, -0.45)) / 0.006);
        crater += 0.12 * exp(-dot(g - float2(-0.35, -0.30), g - float2(-0.35, -0.30)) / 0.005);
        crater += 0.10 * exp(-dot(g - float2(0.50, -0.20), g - float2(0.50, -0.20)) / 0.004);
        crater += 0.10 * exp(-dot(g - float2(-0.10, 0.60), g - float2(-0.10, 0.60)) / 0.004);
    } else {
        crater += 0.14 * exp(-dot(g - float2(0.15, -0.45), g - float2(0.15, -0.45)) / 0.020);
    }
    return limb * (1.0 - min(sea + crater, 0.55));
}

float3
moon(float2 p, float U, float2 c, float round_n_phase, float vis, float face, float tt) {
    float R = moon_radius();
    float2 g = floor(p / U) + 0.5 - c / U;   // scene pixels from the centre, to a fraction of a pixel
    if (face > 0.3) g.x += frac(tt * 9.0) < 0.5 ? 1.0 : -1.0;   // the pumpkin shakes with laughter
    float dist = length(g);
    if (dist > R * 2.7) return float3(0.0);
    if (SEASON == 3) return heart_moon(g, R, tt) * vis;
    float phase = round_n_phase;
    // The edges are blended by how much of the cell is covered, so that the moon glides instead
    // of stepping from cell to cell.
    float cov = saturate(R - dist + 0.5);
    // The soft glow around it follows the shape of the lit part: for a pixel outside the disk, look
    // at the point of the rim that is nearest to it and ask how lit that point is. The dark side
    // of a crescent hardly glows. A full moon is as before.
    float2 q = dist > 0.001 ? g * (R / dist) : float2(0.0);
    float2 qi = q * 0.70;                      // a little inside the rim: is there light there?
    float w = smoothstep(-0.25 * R, 0.25 * R, moon_edge(qi.y / R, 2.0 * phase - 1.0, R) - qi.x);
    float glow = 0.10 * (0.35 + 0.65 * phase) * (0.15 + 0.85 * w) * (1.0 - smoothstep(R, R * 2.4, length(g - float2(-0.25 * R * sqrt(1.0 - phase), 0.0))));
    float lit = glow;
    if (cov > 0.0) {
        // The lit part ends at an ellipse (see moon_lit); the rest keeps a faint earthshine.
        float body = lerp(MOON_EARTHSHINE, 1.0, moon_lit(g, R, phase));
        if (SEASON != 7) body *= moon_surface(g / R, R);
        if (face > 0.0) body *= 1.0 - 0.93 * face * pumpkin_cut(g / R, tt);
        lit = lerp(glow, body, cov);
    }
    return moon_colour() * (lit * vis);
}

// A shooting star for a command that has just finished.
float3
command_star(float2 p, float U, float W, float H, uint ts, float fr, float running, float age) {
    if (!COMMAND_STAR) return float3(0.0);
    if (running > 0.5 || age < 0.0) return float3(0.0);
    float t_event = float(ts) + fr - age;   // when it finished, the same on every frame
    uint h = hash2(uint(max(t_event, 0.0)), 5555u);
    return streak(p, U, W, H, h, age, 0.0, 0.0);
}

// A star that stays where the left mouse button was last pressed. kitty does
// not say when the click happened, so the star flashes every 5 seconds instead:
// it lights up at once with a long cross and then fades down to a faint glow.
// While the button is held down it stays big and bright.
float3
click_star(float2 p, float U, float2 vp, float4 mouse_pos, float held, float tt) {
    float2 uv = mouse_pos.zw;
    if (uv.x <= 0.0 || uv.y <= 0.0 || uv.x >= 1.0 || uv.y >= 1.0) return float3(0.0);
    float2 a = abs(floor(p / U) - floor(uv * vp / U));
    float flash = exp(-frac(tt / 5.0) * 4.0);   // 1 at the instant of the flash, then fading
    float arm = held > 0.5 ? 8.0 : 3.0 + 5.0 * flash;
    float level = held > 0.5 ? 1.3 : 0.25 + 0.75 * flash;
    float v = 0.0;
    if (a.x == 0.0 && a.y == 0.0) v = 1.0;
    else if ((a.x == 0.0 || a.y == 0.0) && max(a.x, a.y) <= arm) v = 0.8 * (1.0 - max(a.x, a.y) / (arm + 1.0));
    else if (a.x == 1.0 && a.y == 1.0) v = 0.35 * (0.4 + 0.6 * flash);
    return STAR_TINT * (v * level * 1.2);
}

// ---------------------------------------------------------------------------
// Seasonal visitors
// ---------------------------------------------------------------------------

// Christmas: a sleigh with four reindeer. The sprites are drawn here cell by cell. A deer is 14
// columns by 10 rows (two frames of running legs, the left-most column is the highest bit), the
// sleigh 22 by 11, the sack and the red clothes in a second mask.
static const uint XM_DEER[20] = {
    0x00000au, 0x000006u, 0x00003fu, 0x001ffbu, 0x003ffcu, 0x001ffcu, 0x000ffcu, 0x000808u, 0x001004u, 0x002002u, 0x00000au, 0x000006u, 0x00003fu, 0x001ffbu, 0x003ffcu, 0x001ffcu, 0x000ffcu, 0x000410u, 0x000410u, 0x000630u };
static const uint XM_SLEIGH[11] = {
    0x000000u, 0x000000u, 0x000380u, 0x000000u, 0x000000u, 0x0ffffcu, 0x1ffffeu, 0x1ffffeu, 0x0ffffdu, 0x07fff9u, 0x19fff6u };
static const uint XM_SACK[11] = {
    0x000300u, 0x03c380u, 0x07e000u, 0x07e7c0u, 0x07e7c0u, 0x000000u, 0x000000u, 0x000000u, 0x000000u, 0x000000u, 0x000000u };

static const int XM_LEN = 100;   // columns from the back of the sleigh to the nose of the front deer

// Christmas: the sleigh crosses the sky, bobbing a little, leaving twinkling dots. While the moon
// is high it flies at the height of the moon, and inside the moon's disk it is a black silhouette
// (the moon's light is taken away there, see g_sil); everywhere else it is lit.
float3
santa(float2 p, float U, float W, float H, uint ts, float fr, float2 moon_c, float moon_R, float moon_vis, float sky_clear) {
    Event e = make_event(ts, fr, SANTA_SLOT, SANTA_CHANCE, 30.0, 10.0, 2512u);
    if (!e.active) return float3(0.0);

    float u = e.lt / e.dur;
    bool left = rnd(e.h, 3u) < 0.5;
    float x0 = lerp(-float(XM_LEN + 70) * U, W + 2.0 * U, left ? 1.0 - u : u);
    // The usual band, or the height of the moon while the moon is up there.
    float band = H * fly_y(lerp(SANTA_Y_MIN, SANTA_Y_MAX, rnd(e.h, 4u)));
    float follow = smoothstep(0.30, 0.55, moon_c.y / H) * smoothstep(0.3, 0.7, moon_vis);
    float y_moon = max(moon_c.y - 5.0 * U, H * fly_y(SANTA_Y_MIN));
    float y0 = lerp(band, y_moon, follow) + sin(e.lt * 0.7) * 3.0 * U;
    float2 cell = floor(p / U);
    float2 g = cell - floor(float2(x0, y0) / U);

    // Local column: 0 at the back of the sleigh, XM_LEN - 1 at the nose of the front deer.
    int lx = int(left ? float(XM_LEN - 1) - g.x : g.x);
    int gy = int(g.y);
    // The team rides a wave: every deer, and the sleigh, is a little higher or lower than its
    // neighbour, and the wave runs back from the front.
    float wph = e.lt * 2.2;
    float wave_at = 5.0 * sin(wph + float(lx) * 0.075);
    int uc = lx < 22 ? 11 : (lx < 28 ? 25 : 28 + min((lx - 28) / 18, 3) * 18 + 7);
    int off = int(floor(5.0 * sin(wph + float(uc) * 0.075) + 0.5));
    int gyl = gy - off;
    int off_front = int(floor(5.0 * sin(wph + float(28 + 3 * 18 + 7) * 0.075) + 0.5));
    float3 c = float3(0.0);
    bool solid = false;
    if (lx >= 0 && lx < XM_LEN && gy >= -7 && gy < 19) {
        float3 cream = float3(1.0, 0.85, 0.50) * 0.9;
        if (lx < 22) {
            // The sleigh, with Santa and the sack.
            uint bit = uint(21 - lx);
            int row = 10 - gyl;
            if (row >= 0 && row < 11) {
                if (((XM_SLEIGH[row] >> bit) & 1u) != 0u) { c = cream; solid = true; }
                if (((XM_SACK[row] >> bit) & 1u) != 0u) {
                    // Santa's red clothes are in the low bits; the sack behind him (bit 13 and up) is white.
                    c = bit >= 13u ? float3(0.95, 0.95, 1.0) * 0.9 : float3(1.0, 0.14, 0.14);
                    solid = true;
                }
            }
        } else if (lx >= 28) {
            // Four reindeer, each running with its own beat.
            int k = (lx - 28) / 18;
            int cx = (lx - 28) - k * 18;
            if (k < 4 && cx < 14 && gyl >= 0 && gyl < 10) {
                int frame = (int(floor(e.lt * 6.0)) + k) & 1;
                int row = 9 - gyl;
                if (((XM_DEER[frame * 10 + row] >> uint(13 - cx)) & 1u) != 0u) {
                    c = cream * 0.95;
                    solid = true;
                    if (k == 3 && cx == 13 && row == 3) c = float3(1.0, 0.10, 0.10);   // Rudolph
                }
            }
        }
        // The reins: a thin line from the sleigh to the front deer, following the wave.
        if (!solid && lx >= 22 && lx < 28 + 4 * 18 - 4 && gy == 5 + int(floor(wave_at + 0.5))) {
            int cx2 = (lx - 28) - ((lx - 28) / 18) * 18;
            if (lx < 28 || cx2 >= 14 || cx2 < 0) { c = cream * 0.45; solid = true; }
        }
    }
    // Rudolph's nose glows a little.
    {
        float nx = float(XM_LEN - 1 - 1) + 0.5;
        float lxf = left ? float(XM_LEN - 1) - g.x : g.x;
        float2 dn = float2(lxf + 0.5 - nx, g.y + 0.5 - 6.0 - float(off_front));
        if (!solid && lxf > 0.0) c += float3(1.0, 0.1, 0.1) * (0.5 * exp(-dot(dn, dn) / 5.0));
    }
    // A trail of tiny lights left in the sky: they stay where they were dropped, twinkle and fade.
    if (!solid && lx < 0 && lx > -70) {
        float fade = 1.0 + float(lx) / 70.0;
        float wob = 4.0 + 3.0 * sin(float(lx) * 0.09 + e.lt * 0.7);
        if (abs(g.y - wob - 1.0) < 6.0) {
            uint hs = hash3(uint(int(cell.x) + 4096), uint(int(cell.y) + 4096), e.h);
            if (rnd(hs, 0u) < 0.09 * fade) {
                float tw = 0.55 + 0.45 * sin(e.lt * (3.0 + 4.0 * rnd(hs, 2u)) + 6.28 * rnd(hs, 3u));
                c = lerp(float3(1.0, 0.85, 0.40), float3(1.0), rnd(hs, 1u)) * (fade * tw);
            }
        }
    }

    float env = event_env(e, 1.0) * sky_clear;
    // Inside the moon the sleigh is a silhouette: no light of its own, and the moon behind goes dark.
    if (solid) {
        float d = length(cell + 0.5 - moon_c / U);
        float sil = saturate(moon_R - d + 0.5) * smoothstep(0.1, 0.5, moon_vis) * env;
        c *= 1.0 - sil;
        g_sil = max(g_sil, sil);
    }
    return c * env;
}

// How much the snow crystals and the soft lights are shown: only while the sleigh is out.
float
xmas_sky_env(uint ts, float fr) {
    Event e = make_event(ts, fr, SANTA_SLOT, SANTA_CHANCE, 30.0, 10.0, 2512u);
    return e.active ? event_env(e, 6.0) : 0.0;
}

// Christmas: snow crystals drifting slowly and twinkling, in three sizes. Six arms, and on each arm
// two pairs of side branches, all drawn on the pixel grid.
float3
snow_crystals(float2 p, float U, float W, float H, float tt, float fade) {
    float3 acc = float3(0.0);
    float2 cell = floor(p / U);
    for (int i = 0; i < 12; i++) {
        uint hi = hash2(uint(i), 8800u);
        int sz = i % 3;
        float R = 7.5 + 2.0 * float(sz);               // 15, 19 and 23 cells across
        float k1 = 12.0 + floor(rnd(hi, 0u) * 20.0);   // whole number of turns per hour, so the loop is seamless
        float k2 = 8.0 + floor(rnd(hi, 1u) * 16.0);
        float cx = (0.08 + 0.84 * rnd(hi, 2u)) * W / U + sin(6.2831853 * k1 * tt / 3600.0 + 6.28 * rnd(hi, 3u)) * 34.0;
        float cy = (0.20 + 0.58 * rnd(hi, 4u)) * H / U + sin(6.2831853 * k2 * tt / 3600.0 + 6.28 * rnd(hi, 5u)) * 10.0;
        float2 g = cell + 0.5 - float2(cx, cy);
        float r = length(g);
        if (r > R + 1.0) continue;
        // Fold the picture into one twelfth of the circle: s along the nearest arm, t across it.
        float a = atan2(g.y, g.x) + 3.14159265 - 1.5707963;   // an arm points straight up
        float ad = abs(fmod(a + 0.5235988, 1.0471976) - 0.5235988);
        float s = r * cos(ad);
        float t = r * sin(ad);
        float2 q = float2(s, t);
        float d = length(float2(s - clamp(s, 0.0, R), t));    // the arm
        // Two pairs of side branches, parallel to the neighbouring arms; the neighbour's own
        // branches are the same shapes seen from this side of the fold.
        for (int b = 0; b < 2; b++) {
            float s0 = R * (b == 0 ? 0.45 : 0.72);
            float L = R * (b == 0 ? 0.34 : 0.22);
            float2 o1 = float2(s0, 0.0);
            float2 d1 = float2(0.5, 0.8660254);
            float2 o2 = s0 * d1;
            float2 d2 = float2(1.0, 0.0);
            d = min(d, length(q - o1 - d1 * clamp(dot(q - o1, d1), 0.0, L)));
            d = min(d, length(q - o2 - d2 * clamp(dot(q - o2, d2), 0.0, L)));
        }
        d = min(d, max(r - 1.2, 0.0));   // a small hub
        float v = saturate((0.85 - d) * 2.2);   // crisp lines, about a cell wide
        float tw = 0.60 + 0.40 * sin(tt * (0.9 + 1.6 * rnd(hi, 6u)) + 6.28 * rnd(hi, 7u));
        float lvl = (0.70 + 0.12 * float(sz)) * tw;
        acc += float3(0.78, 0.92, 1.0) * (v * lvl);
    }
    return acc * fade;
}

// Christmas: a few big soft discs of light high in the sky, so faint that text stays clear. Each
// one drifts and breathes slowly, and has a rim a little brighter than its middle.
float3
xmas_bokeh(float2 p, float U, float W, float H, float tt, float fade) {
    float3 acc = float3(0.0);
    float2 pc = floor(p / U) + 0.5;
    for (int i = 0; i < 10; i++) {
        uint hi = hash2(uint(i), 8900u);
        float R = 12.0 + 28.0 * rnd(hi, 0u) * rnd(hi, 1u) + 4.0 * rnd(hi, 1u);   // mostly the smaller sizes
        float k1 = 4.0 + floor(rnd(hi, 2u) * 10.0);
        float k2 = 6.0 + floor(rnd(hi, 3u) * 10.0);
        float k3 = 10.0 + floor(rnd(hi, 4u) * 20.0);
        float cx = (0.05 + 0.90 * rnd(hi, 5u)) * W / U + sin(6.2831853 * k1 * tt / 3600.0 + 6.28 * rnd(hi, 6u)) * 18.0;
        float cy = (0.52 + 0.44 * rnd(hi, 7u)) * H / U + sin(6.2831853 * k2 * tt / 3600.0 + 6.28 * rnd(hi, 8u)) * 8.0;
        float d = length(pc - float2(cx, cy));
        if (d > R + 2.0) continue;
        float body = 1.0 - smoothstep(R - 1.5, R, d);
        float rim = exp(-pow((d - R * 0.93) / (0.07 * R + 0.6), 2.0));
        float br = 0.75 + 0.25 * sin(6.2831853 * k3 * tt / 3600.0 + 6.28 * rnd(hi, 9u));
        float hue = rnd(hi, 10u);
        float3 col = hue < 0.4 ? float3(1.0, 0.85, 0.55) : (hue < 0.7 ? float3(0.70, 0.85, 1.0) : float3(1.0, 0.65, 0.70));
        acc += col * ((0.045 * body + 0.035 * rim * body) * br);
    }
    return acc * fade;
}

// A point on the outline of a heart. f goes 0 to 1 once around, starting and
// ending at the bottom tip. Result is in scene pixels from the middle.
float2
heart_point(float f) {
    float t = 3.14159265 * (1.0 + 2.0 * f);
    float s = sin(t);
    return float2(16.0 * s * s * s,
                  13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t)) * HEART_SCALE;
}

// Where a heart goes so that it keeps clear of the heart-shaped moon: on the far side of the
// window from where the moon was when the event began (the moon crosses from 0.20 to 0.80 of the
// width over the round). sep is how far from the moon, as a fraction of the width.
float
heart_x(float W, float lt, float r, float sep) {
    float t = saturate((g_round_ph - lt / float(round_len())) / FADE_START);
    float mx = lerp(0.20, 0.80, t);
    float x = mx < 0.5 ? mx + sep + 0.06 * r : mx - sep - 0.06 * r;
    return W * clamp(x, 0.14, 0.86);
}

// Valentine: a saucer comes in, draws a heart with a trail of light, flies off,
// and the heart glows for a while before it fades.
float3
valentine(float2 p, float U, float W, float H, uint ts, float fr) {
    Event e = make_event(ts, fr, VALENTINE_SLOT, VALENTINE_CHANCE, 24.0, 0.0, 1402u);
    if (!e.active) return float3(0.0);
    float lt = e.lt;

    float2 ctr = floor(float2(heart_x(W, lt, rnd(e.h, 3u), 0.40), H * 0.58) / U);
    float2 g = floor(p / U) - ctr;
    float3 pink = float3(1.0, 0.30, 0.52);
    float3 acc = float3(0.0);

    const float T0 = 3.0;    // drawing starts
    const float T1 = 11.0;   // drawing ends
    const float N = 220.0;   // points along the outline
    float glow = lt > T1 ? 0.80 + 0.20 * sin((lt - T1) * 4.0) : 1.0;
    float out_fade = 1.0 - smoothstep(19.0, 24.0, lt);

    if (abs(g.x) < 32.0 * HEART_SCALE + 2.0 && abs(g.y + 4.0 * HEART_SCALE) < 22.0 * HEART_SCALE + 2.0) {
        float drawn = saturate((lt - T0) / (T1 - T0));
        int count = int(drawn * N);
        for (int s = 0; s <= 220; s++) {
            if (s > count) break;
            float2 q = floor(heart_point(float(s) / N));
            if (all(g == q)) {
                float age = lt - (T0 + (T1 - T0) * float(s) / N);
                float b = 0.55 + 0.45 * exp(-age * 2.0);
                acc = max(acc, lerp(pink, float3(1.0, 0.85, 0.9), exp(-age * 2.5)) * b);
            }
        }
    }
    acc *= glow * out_fade;

    // The saucer: it flies in, follows the pen, then flies away.
    float2 tip = heart_point(0.0);
    float2 pos;
    if (lt < T0) {
        float2 from = tip + float2(-0.35 * W / U, 0.40 * H / U);
        pos = lerp(from, tip, smoothstep(0.0, T0, lt));
    } else if (lt <= T1) {
        pos = heart_point((lt - T0) / (T1 - T0));
    } else {
        float2 to = tip + float2(0.45 * W / U, 0.45 * H / U);
        pos = lerp(tip, to, smoothstep(T1, T1 + 4.0, lt));
    }
    pos += float2(0.0, 3.0);   // the saucer rides above the pen
    float vis = smoothstep(0.0, 0.6, lt) * (1.0 - smoothstep(T1 + 3.0, T1 + 4.0, lt));
    if (vis > 0.0) {
        float2 gs = g - floor(pos);
        acc += saucer(gs, lt) * vis;
    }
    return acc;
}

// ---------------------------------------------------------------------------
// More seasons: Tanabata, Tsukimi, Sakura, Halloween
// ---------------------------------------------------------------------------

// Is the pixel at column lx of a sprite row lit? Column 0 is the highest bit.
bool
spr(uint row, int lx) {
    return lx >= 0 && lx < 32 && ((row >> (31u - uint(lx))) & 1u) != 0u;
}

// The middle line of the Milky Way at horizontal position u (0 to 1). t60 is a
// slow breathing clock that makes the band sway a little.
float
band_centre(float u, float H, float t60) {
    return H * (0.38 + 0.50 * u) + (vnoise(u * 3.0 + 0.5 * sin(t60), 71u) - 0.5) * 0.10 * H;
}

// A bright star: a point with a cross, g is the offset in scene pixels.
float
cross_star(float2 g) {
    float2 a = abs(g);
    float m = max(a.x, a.y);
    if (m == 0.0) return 1.6;
    if ((a.x == 0.0 || a.y == 0.0) && m <= 5.0) return 1.1 / m;
    return 0.0;
}

// Valentine, the heart of stars: stars light up one by one along the outline of a heart, then
// faint lines join them, and it fades away.
float3
heart_stars(float2 p, float U, float W, float H, uint ts, float fr) {
    Event e = make_event(ts, fr, 300u, 0.8, 30.0, 0.0, 1502u);
    if (!e.active) return float3(0.0);
    float lt = e.lt;
    float2 ctr = floor(float2(heart_x(W, lt, rnd(e.h, 3u), 0.33), H * 0.62) / U);
    float2 g = floor(p / U) - ctr;
    const float S = 0.9;
    float3 acc = float3(0.0);
    if (abs(g.x) < 18.0 * HEART_SCALE * S + 6.0 && g.y > -18.0 * HEART_SCALE * S - 6.0 && g.y < 13.0 * HEART_SCALE * S + 6.0) {
        for (int i = 0; i < 18; i++) {
            float ti = 2.0 + float(i) * 0.75;
            float b = smoothstep(0.0, 0.6, lt - ti);
            if (b <= 0.0) continue;
            float2 q = floor(heart_point(float(i) / 18.0) * S);
            acc += float3(1.0, 0.85, 0.92) * (cross_star(g - q) * 0.55 * b * (0.85 + 0.15 * sin(lt * 3.0 + float(i))));
        }
        float line_env = smoothstep(17.0, 20.0, lt);
        if (line_env > 0.0) {
            for (int s = 0; s <= 220; s++) {
                float2 q = floor(heart_point(float(s) / 220.0) * S);
                if (all(g == q)) acc += float3(1.0, 0.45, 0.65) * (0.25 * line_env);
            }
        }
    }
    return acc * (1.0 - smoothstep(26.0, 30.0, lt));
}

// Valentine, two shooting stars: they start together at the bottom tip of a heart, each draws one
// side of it, and meet at the top. The heart they draw glows for a while.
float3
heart_meteors(float2 p, float U, float W, float H, uint ts, float fr) {
    Event e = make_event(ts, fr, 240u, 0.9, 16.0, 0.0, 1603u);
    if (!e.active) return float3(0.0);
    float lt = e.lt;
    float2 ctr = floor(float2(heart_x(W, lt, rnd(e.h, 3u), 0.33), H * 0.60) / U);
    float2 g = floor(p / U) - ctr;
    const float S = 1.0;
    const float T0 = 1.0;
    const float T1 = 9.0;
    float prog = saturate((lt - T0) / (T1 - T0));
    float3 acc = float3(0.0);
    if (prog > 0.0 && abs(g.x) < 18.0 * HEART_SCALE * S + 6.0 && g.y > -18.0 * HEART_SCALE * S - 6.0 && g.y < 13.0 * HEART_SCALE * S + 6.0) {
        float head = prog * 110.0;
        for (int s = 0; s <= 110; s++) {
            if (float(s) > head) break;
            float f = 0.5 * float(s) / 110.0;
            float age = (head - float(s)) / 110.0 * (T1 - T0);
            float b = 0.35 + 0.65 * exp(-age * 1.5);
            float3 col = lerp(float3(1.0, 0.45, 0.65), float3(1.0, 0.95, 0.95), exp(-age * 4.0));
            float2 qa = floor(heart_point(f) * S);
            float2 qb = floor(heart_point(1.0 - f) * S);
            if (all(g == qa) || all(g == qb)) acc = max(acc, col * b);
        }
    }
    return acc * (1.0 - smoothstep(11.0, 16.0, lt));
}


// Tanabata: the Milky Way runs diagonally across the sky and shimmers, its stars
// twinkling at their own pace. Orihime (pink) and Hikoboshi (cyan) sit on either
// side of it. Over a round they drift toward each other, a bridge of light is
// laid between them, and just before the round ends they meet.
// rph is how far the round has got, 0 to 1.
float3
tanabata(float2 p, float U, float W, float H, uint ts, float fr, float rph, float vis) {
    float tw = float(ts % 10u) + fr;               // repeats every 10 s
    float t60 = (float(ts % 60u) + fr) * 0.10472;  // one full turn per 60 s
    float u = p.x / W;
    float centre = band_centre(u, H, t60);
    float d = (p.y - centre) / U;                  // distance from the middle of the band, scene pixels
    float width = 22.0 + 8.0 * vnoise(u * 5.0 + 0.5 * sin(t60 + 1.0), 72u);
    float dens = exp(-(d * d) / (2.0 * width * width));
    float lane = 0.55 + 0.45 * vnoise(u * 14.0 + d * 0.02 + 0.8 * sin(t60 + 2.0), 73u);   // dark lanes that drift
    float flow = 0.80 + 0.20 * sin(t60 * 2.0 - u * 9.0);                                   // light that travels along the band
    float3 acc = float3(0.55, 0.60, 0.95) * (dens * lane * flow * 0.10);

    float2 cell = floor(p / U);
    uint hs = hash2(uint(int(cell.x) + 8192), uint(int(cell.y) + 8192) + 777u);
    if (rnd(hs, 0u) < 0.30 * dens * lane) {
        float k = 1.0 + floor(4.0 * rnd(hs, 3u));   // each star twinkles at its own speed
        float tw1 = 0.2 + 0.4 * (1.0 + sin(tw * 0.62832 * k + rnd(hs, 2u) * 6.2832));
        acc += float3(0.85, 0.90, 1.0) * ((0.3 + 0.7 * rnd(hs, 1u)) * tw1 * flow);
    }

    // Orihime and Hikoboshi, drifting together over the round.
    float m = smoothstep(0.10, 0.90, rph);
    float2 meet = float2(0.5 * W, band_centre(0.5, H, t60));
    float2 Ao = float2(0.22 * W, band_centre(0.22, H, t60) + 40.0 * U);
    float2 Bo = float2(0.78 * W, band_centre(0.78, H, t60) - 40.0 * U);
    float2 A = lerp(Ao, meet + float2(-2.0 * U, 3.0 * U), m);
    float2 B = lerp(Bo, meet + float2(2.0 * U, -3.0 * U), m);
    float breathe = 0.80 + 0.20 * sin(tw * 0.62832 * 2.0);
    acc += float3(1.00, 0.45, 0.75) * (cross_star(cell - floor(A / U)) * breathe);
    acc += float3(0.35, 0.95, 1.00) * (cross_star(cell - floor(B / U)) * breathe);

    // The bridge of light, laid dot by dot from one to the other.
    float grow = smoothstep(0.55, 0.65, rph) * (1.0 - smoothstep(0.86, 0.90, rph));
    if (grow > 0.0) {
        float2 a0 = floor(A / U);
        float2 ab = floor(B / U) - a0;
        float t = dot(cell - a0, ab) / max(dot(ab, ab), 1.0);
        float i = floor(t * 24.0 + 0.5);
        if (i > 0.0 && i < 24.0) {
            float2 dot_cell = floor(a0 + ab * (i / 24.0) + 0.5);
            float2 dd = abs(cell - dot_cell);
            float reach = smoothstep(0.55, 0.80, rph);
            if (dd.x + dd.y <= 1.0 && i / 24.0 <= reach) {
                // Each dot is a small plus sign in gold, so it stands out from the stars.
                float spark = 0.75 + 0.25 * sin(tw * 3.7 + i);
                float arm = (dd.x + dd.y == 0.0) ? 1.3 : 0.6;
                acc += float3(1.0, 0.85, 0.45) * (arm * spark * grow);
            }
        }
    }

    // When they meet, a soft golden glow with a few rays.
    float joy = smoothstep(0.88, 0.91, rph);
    if (joy > 0.0) {
        float2 g = cell - floor(meet / U);
        float r2 = dot(g, g);
        float pulse = 0.75 + 0.25 * sin(tw * 0.62832 * 4.0);
        float rays = (abs(g.x) < 0.5 || abs(g.y) < 0.5 || abs(abs(g.x) - abs(g.y)) < 0.5) ? 0.35 * exp(-r2 / 400.0) : 0.0;
        acc += float3(1.0, 0.85, 0.55) * ((0.55 * exp(-r2 / 60.0) + rays) * pulse * joy);
    }
    return acc * vis;
}

// The rabbit on the moon, leaping across it: a slim silhouette with its ears laid back.
// 30 columns by 13 rows, in two poses: stretched out (the one it rests in) and gathered
// for the next hop. Every set bit is a dark patch of the moon.
static const uint RABBIT_A[13] = {
    0x00e00000u, 0x007f8000u, 0x003fc000u, 0x00007800u, 0x070fff00u, 0x07ffff80u, 0x03ffffc0u,
    0x01fffe00u, 0x07ffce00u, 0x1c0003c0u, 0x70000060u, 0xc0000000u, 0x00000000u };
static const uint RABBIT_B[13] = {
    0x003f8000u, 0x0007e000u, 0x00007000u, 0x00003e00u, 0x0207ff00u, 0x073fff00u, 0x077fff00u,
    0x03ffe000u, 0x03ffe000u, 0x03ff3800u, 0x03f81e00u, 0x0fe00380u, 0x3c000000u };

// Tsukimi: a big, full harvest moon with the rabbit on it. The rabbit is drawn
// twice as large as it is stored, so each of its pixels is 2x2 scene pixels.
// Every half minute it gathers itself for a moment, then stretches out again.
float3
harvest_moon(float2 p, float U, float2 cpx, float vis, uint ts, float fr, float rain) {
    float R = HARVEST_MOON_RADIUS;
    float2 g = floor(p / U) + 0.5 - cpx / U;   // to a fraction of a pixel, so the moon glides
    float dist = length(g);
    if (dist > R * 2.2) return float3(0.0);
    // In rain the edge goes soft and the rabbit is hidden, as the moon is only a glow in the clouds.
    float cov = saturate((R - dist) / (1.0 + 8.0 * rain) + 0.5);
    float lit = 0.14 * (1.0 - smoothstep(R, R * 2.2, dist));
    if (cov > 0.0) {
        float tt = float(ts % 30u) + fr;
        bool gathered = (tt > 24.0 && tt < 25.2) || (tt > 26.4 && tt < 27.4);
        // The rabbit, looked up between its pixels so that it moves smoothly too.
        float sx = (g.x - 0.5) / 2.0 + 15.0;
        float sy = 6.0 - (g.y - 0.5) / 2.0;
        int ix = int(floor(sx));
        int iy = int(floor(sy));
        float fx0 = sx - floor(sx);
        float fy0 = sy - floor(sy);
        float rabbit = 0.0;
        for (int j = 0; j < 2; j++) {
            int row = iy + j;
            if (row < 0 || row > 12) continue;
            float wy = j == 0 ? 1.0 - fy0 : fy0;
            for (int i = 0; i < 2; i++) {
                float wx = i == 0 ? 1.0 - fx0 : fx0;
                bool b = gathered ? spr(RABBIT_B[row], ix + i) : spr(RABBIT_A[row], ix + i);
                if (b) rabbit += wx * wy;
            }
        }
        // A little mottling, like the dark seas of the real moon.
        float mottle = 0.93 + 0.07 * vnoise(g.x / 9.0 + g.y * 0.37, 5555u);
        rabbit *= 1.0 - saturate(rain * 2.5);
        lit = lerp(lit, lerp(1.0, 0.58, rabbit) * mottle, cov);
    }
    return float3(1.0, 0.90, 0.62) * (lit * vis);
}

// Tsukimi: pampas grass swaying at both edges of the window, with feathery tops.
float3
susuki(float2 p, float U, float W, uint ts, float fr, float vis) {
    float tw = float(ts % 10u) + fr;
    float gx = floor(p.x / U);
    float gy = floor(p.y / U);
    float gW = floor(W / U);
    float3 acc = float3(0.0);
    for (int side = 0; side < 2; side++) {
        float x = side == 0 ? gx : gW - 1.0 - gx;   // scene pixels from this edge
        if (x > 52.0) continue;
        for (int k = 0; k < 8; k++) {
            uint h = hash2(uint(k), 900u + uint(side));
            float base = float(k) * 6.0 + 2.0 + floor(3.0 * rnd(h, 0u));
            float height = 22.0 + 14.0 * rnd(h, 1u);
            if (gy > height) continue;
            float f = gy / height;
            float sway = sin(tw * 0.6283 + float(k) * 1.3 + float(side) * 2.0) * 2.5;
            float sx = floor(base + f * 3.0 + f * f * sway);
            if (x == sx) acc = max(acc, float3(0.75, 0.62, 0.30) * 0.55);
            if (gy > height - 9.0 && abs(x - sx) <= 1.0) acc = max(acc, float3(0.95, 0.85, 0.55) * 0.8);
        }
    }
    return acc * vis;
}

// Sakura: flowers fall in front of everything, and now and then a gust sweeps them up and
// to the right along a wavy ribbon. Three depths: a few big soft flowers near the edges of the
// window, the five-pixel flowers (they turn between a plus and an X; some shine white-pink,
// some sink into violet), and far away single dots.
// Everything is a pure function of the clock. A petal lives a whole number of seconds that
// divides an hour, and a gust is carried as "how much the wind has moved it since it appeared",
// so nothing jumps when a petal starts again or when the hour turns.
static const float PETAL_GUST_SKIP = 0.45;   // share of minutes with no gust at all

// The wind a petal has felt since t0, as (how far it has been pushed, how fast it is pushed now).
// One gust may rise each minute, over about 22 seconds, and each has its own strength.
float2
petal_gust(float tt, float t0) {
    float2 r = float2(0.0);
    int k0 = int(floor(t0 / 60.0));
    int k1 = int(floor(tt / 60.0));
    for (int j = 0; j < 3; j++) {
        int k = k0 + j;
        if (k > k1) break;
        uint ek = uint(k + 6000) % 60u;
        uint hg = hash2(ek, 7717u);
        if (rnd(hg, 0u) < PETAL_GUST_SKIP) continue;
        float st = 0.45 + 0.55 * rnd(hg, 1u);
        float ks = float(k) * 60.0 + 8.0;
        float u = saturate((tt - ks) / 22.0);
        float u0 = saturate((t0 - ks) / 22.0);
        r.x += st * (u * u * (3.0 - 2.0 * u) - u0 * u0 * (3.0 - 2.0 * u0));
        r.y += st * 6.0 * u * (1.0 - u) / 22.0;
    }
    return r;
}

// Where a petal is (xy, in cells) and how fast the wind is carrying it (zw, cells per second).
float4
petal_state(uint h, float tt, float ph, float life, float Wc, float Hc, float wind) {
    float2 gu = petal_gust(tt, tt - ph * life);
    float w = (0.35 + 0.65 * rnd(h, 8u)) * wind * 0.55 * Wc;
    float dx = gu.x * w;
    float kk = 6.2831853 / (0.6 * Wc);
    float amp = 0.05 * Hc;
    float dy = 0.45 * dx + amp * sin(kk * dx);          // the wavy ribbon
    float vx = gu.y * w;
    float vy = vx * (0.45 + amp * kk * cos(kk * dx));
    float swf = 3.0 + floor(3.0 * rnd(h, 5u));
    float sway = 2.5 * sin(ph * 6.2831853 * swf + rnd(h, 4u) * 6.2831853);
    float x0 = Wc * (-0.15 + 1.2 * rnd(h, 2u));
    float y0 = Hc * (1.08 - 1.16 * ph);
    return float4(x0 + sway + dx, y0 + dy, vx, vy);
}

float3
petals(float2 p, float U, float W, float H, uint ts, float fr, float vis) {
    float2 g = floor(p / U);
    float Wc = floor(W / U);
    float Hc = floor(H / U);
    float tt = float(ts % 3600u) + fr;
    bool hw = g_scene == 4;                               // the highway: keep it calm
    float wind = PETAL_WIND * (hw ? 0.35 : 1.0);
    float dens = PETAL_DENSITY * (hw ? 0.6 : 1.0);
    float3 acc = float3(0.0);

    // Middle: the five-pixel flowers.
    for (uint i = 0u; i < 96u; i++) {
        uint h = hash3(i, 1u, 8808u);
        if (rnd(h, 0u) > dens * 1.5) continue;
        float life = 45.0 + 15.0 * floor(3.0 * rnd(h, 6u));          // 45, 60 or 75
        float ph = frac(tt / life + rnd(h, 3u));
        float4 st = petal_state(h, tt, ph, life, Wc, Hc, wind);
        float2 o = g - floor(st.xy);
        float2 v = st.zw;
        float sp = length(v);
        float tl = hw ? 0.0 : min(sp * 0.33, 9.0);           // the streak a fast petal leaves
        if (abs(o.x) > 2.0 + tl || abs(o.y) > 2.0 + tl) continue;
        float fe = smoothstep(0.0, 0.04, ph) * (1.0 - smoothstep(0.94, 1.0, ph));
        float tone = rnd(h, 9u);
        bool dark = tone < 0.30;
        bool shine = tone > 0.85;
        float3 cArm = dark ? float3(0.60, 0.32, 0.78) * 0.55 : (shine ? float3(1.0, 0.72, 0.84) : float3(1.0, 0.42, 0.62) * 0.85);
        float3 cHeart = dark ? float3(0.75, 0.55, 0.85) * 0.6 : float3(1.0, 0.80, 0.88) * 0.95;
        bool turn = ((int(tt * 1.5 + rnd(h, 7u) * 8.0)) & 1) == 0;
        float2 a = abs(o);
        if (a.x == 0.0 && a.y == 0.0) {
            acc = max(acc, cHeart * fe);
        } else if (turn ? (a.x + a.y == 1.0) : (a.x == 1.0 && a.y == 1.0)) {
            acc = max(acc, cArm * fe);
        }
        if (tl > 0.8) {
            float2 sg = -v * 0.33;
            float hh = saturate(dot(o, sg) / max(dot(sg, sg), 0.001));
            if (length(o - sg * hh) < 1.05) acc = max(acc, cArm * (fe * 0.55 * (1.0 - hh)));
        }
    }

    // Far: single dots that sink slowly and drift a little.
    for (uint i = 0u; i < 64u; i++) {
        uint h = hash3(i, 2u, 8808u);
        if (rnd(h, 0u) > dens * 1.8) continue;
        float life = (rnd(h, 6u) < 0.5) ? 90.0 : 120.0;
        float ph = frac(tt / life + rnd(h, 3u));
        float x = Wc * (-0.05 + 1.1 * rnd(h, 2u)) + 0.22 * Wc * ph + 3.0 * sin(ph * 31.0 + rnd(h, 4u) * 6.2832);
        float y = Hc * (1.04 - 1.08 * ph);
        if (g.x != floor(x) || g.y != floor(y)) continue;
        float fe = smoothstep(0.0, 0.04, ph) * (1.0 - smoothstep(0.94, 1.0, ph));
        acc = max(acc, float3(1.0, 0.55, 0.75) * ((0.30 + 0.12 * sin(tt * 1.7 + rnd(h, 5u) * 6.2832)) * fe));
    }

    // Near: a few big, soft petals (and now and then a whole flower) close to the edges of the
    // window, out of the way of the text. A petal is a teardrop with a small notch at its tip,
    // deep pink at the base and pale at the tip, turning over as it falls.
    if (!hw) {
        float edge = min(p.x / W, 1.0 - p.x / W);
        float em = 1.0 - smoothstep(0.17, 0.33, edge);
        if (em > 0.0) {
            for (uint i = 0u; i < 16u; i++) {
                uint h = hash3(i, 3u, 8808u);
                bool flower = i < 2u;
                if (rnd(h, 0u) > (flower ? 0.5 : 0.40) * PETAL_BIG * (g_scene == 0 ? 0.5 : 1.0)) continue;
                float life = (rnd(h, 6u) < 0.5) ? 40.0 : 50.0;
                float ph = frac(tt / life + rnd(h, 3u));
                float4 st = petal_state(h, tt, ph, life, Wc, Hc, wind * 1.3);
                float2 o = g + 0.5 - (floor(st.xy) + 0.5);
                if (length(o) > 11.0) continue;
                float fe = smoothstep(0.0, 0.05, ph) * (1.0 - smoothstep(0.92, 1.0, ph));
                float rot = rnd(h, 7u) * 6.2832 + tt * 0.5 * (rnd(h, 5u) < 0.5 ? 1.0 : -1.0);
                float cr = cos(rot);
                float sr = sin(rot);
                float2 q = float2(cr * o.x + sr * o.y, -sr * o.x + cr * o.y);
                if (flower) {
                    float rr = length(o);
                    float R = 6.5 * (0.62 + 0.38 * abs(cos(2.5 * atan2(q.y, q.x))));
                    float cov = 1.0 - smoothstep(0.65, 1.0, rr / R);
                    float3 c = lerp(float3(1.0, 0.45, 0.62), float3(1.0, 0.88, 0.93), smoothstep(0.2, 0.9, rr / R));
                    acc = max(acc, c * (0.55 * cov * fe * em));
                } else {
                    // the petal turns over: seen from the side it gets thin
                    float tilt = 0.40 + 0.60 * abs(cos(tt * 0.7 + rnd(h, 8u) * 6.2832));
                    float L = 7.0;
                    float t = saturate((q.x / L + 1.0) * 0.5);
                    float hwid = 4.6 * tilt * sin(3.14159 * pow(t, 0.7));
                    float d = hwid - abs(q.y);
                    if (t > 0.85) d = min(d, abs(q.y) - (t - 0.85) * L * 0.9 * tilt);   // the notch
                    float cov = saturate(d / 1.6) * step(0.0, q.x + L) * step(q.x, L);
                    float3 c = lerp(float3(1.0, 0.40, 0.60), float3(1.0, 0.84, 0.91), smoothstep(0.1, 0.9, t));
                    acc = max(acc, c * (0.55 * cov * fe * em));
                }
            }
        }
    }
    return acc * vis;
}

// Sakura: a blossoming branch reaches into both top corners.
float3
sakura_branches(float2 p, float U, float W, float H, uint ts, float fr, float vis) {
    float tw = float(ts % 10u) + fr;
    float2 cell = floor(p / U);
    float gW = floor(W / U);
    float gH = floor(H / U);
    float3 acc = float3(0.0);
    for (int side = 0; side < 2; side++) {
        float x = side == 0 ? cell.x : gW - 1.0 - cell.x;   // scene pixels from this side
        float y = gH - 1.0 - cell.y;                         // scene pixels from the top
        if (x > 125.0 || y > 95.0) continue;
        float yb = floor(2.0 + 0.45 * x + 2.0 * sin(x * 0.22 + float(side) * 2.0));   // the branch
        float dy = y - yb;
        if (dy == 0.0) acc = max(acc, float3(0.50, 0.30, 0.18) * 0.7);
        // three twigs hanging from it
        for (int k = 0; k < 3; k++) {
            float tx = 30.0 + 30.0 * float(k);
            float ty = floor(2.0 + 0.45 * tx + 2.0 * sin(tx * 0.22 + float(side) * 2.0));
            if (abs(x - tx - 0.5 * (y - ty)) < 0.5 && y > ty && y < ty + 14.0) acc = max(acc, float3(0.50, 0.30, 0.18) * 0.7);
        }
        // blossoms gather around the branch and the twigs
        float near = min(abs(dy), 99.0);
        for (int k = 0; k < 3; k++) {
            float tx = 30.0 + 30.0 * float(k);
            float ty = floor(2.0 + 0.45 * tx + 2.0 * sin(tx * 0.22 + float(side) * 2.0));
            float2 q = float2(x - tx - 7.0, y - ty - 13.0);   // near the tip of the twig
            near = min(near, max(length(q) - 4.5, 0.0));
        }
        if (near < 6.0) {
            uint hb = hash3(uint(int(cell.x) + 4096), uint(int(cell.y) + 4096), 9100u + uint(side));
            if (rnd(hb, 0u) < 0.70 * (1.0 - near / 6.0)) {
                float sh = 0.80 + 0.20 * sin(tw * 0.62832 + rnd(hb, 1u) * 6.2832);
                float3 c = (rnd(hb, 2u) < 0.25) ? float3(1.0, 0.80, 0.88) : float3(1.0, 0.45, 0.65);
                acc = max(acc, c * (0.80 * sh));
            }
        }
    }
    return acc * vis;
}

// Halloween figures, drawn from shapes instead of bitmaps so that they can be big and can bend and
// sway. Every shape is a tapered capsule; the figure is the union of them. The shader only adds
// light, so a dark figure shows as a dim violet fill with a brighter rim; and where it passes in
// front of the moon the moon's light is taken away, leaving a black silhouette (see g_sil).
static float g_sil = 0.0;

float
cap(float2 q, float2 a, float2 b, float ra, float rb) {
    float2 pa = q - a;
    float2 ba = b - a;
    float h = saturate(dot(pa, ba) / dot(ba, ba));
    return length(pa - ba * h) - lerp(ra, rb, h);
}

float2
rot2(float2 v, float a) {
    float c = cos(a);
    float s = sin(a);
    return float2(c * v.x - s * v.y, s * v.x + c * v.y);
}

// The witch, about 42 cells long, facing right with the broom's middle at the origin.
// q is in cells from there (already mirrored and tilted). Returns the signed distance
// of the figure; col gets the colour that goes with the nearest part.
float
witch_shape(float2 q, float wave, float tt, out float3 col) {
    float3 violet = float3(0.55, 0.32, 0.85);
    float d = 1.0e9;
    col = violet;
    float dd;
    // The broom: a long handle and a thick brush of straw trailing behind.
    dd = cap(q, float2(-15.0, -1.0), float2(16.0, 2.0), 0.7, 0.6);
    if (dd < d) { d = dd; col = float3(0.75, 0.45, 0.20); }
    dd = cap(q, float2(-15.0, -1.0), float2(-28.0, -3.0 + wave), 0.9, 4.2);
    if (dd < d) { d = dd; col = float3(1.00, 0.62, 0.25) * (0.55 + 0.25 * sin(q.y * 2.0 + q.x * 0.3)); }
    // The skirt and cloak, streaming back.
    dd = cap(q, float2(3.0, 4.5), float2(-14.0, 2.0 + 0.6 * wave), 5.0, 1.2);
    if (dd < d) { d = dd; col = violet; }
    // The body leaning forward, the arm to the broom, the leg and boot.
    dd = cap(q, float2(3.0, 5.0), float2(5.0, 11.0), 3.5, 2.7);
    if (dd < d) { d = dd; col = violet; }
    dd = cap(q, float2(5.0, 9.5), float2(11.0, 3.5), 0.9, 0.7);
    if (dd < d) { d = dd; col = violet; }
    dd = cap(q, float2(2.0, 2.0), float2(4.0, -3.5), 1.0, 0.9);
    if (dd < d) { d = dd; col = violet; }
    // The head, with long hair flying behind.
    dd = length(q - float2(6.0, 14.5)) - 2.3;
    if (dd < d) { d = dd; col = float3(0.80, 0.62, 0.55); }
    dd = cap(q, float2(4.0, 14.5), float2(-9.0, 11.5 + 0.8 * wave), 0.9, 0.3);
    if (dd < d) { d = dd; col = violet * 0.9; }
    dd = cap(q, float2(4.5, 13.0), float2(-6.0, 9.0 + 0.6 * wave), 0.8, 0.3);
    if (dd < d) { d = dd; col = violet * 0.9; }
    // The pointed hat, its tip curling back.
    float2 hb = (q - float2(6.0, 16.3)) / float2(6.5, 1.0);
    dd = (length(hb) - 1.0) * 1.0;
    if (dd < d) { d = dd; col = violet; }
    dd = cap(q, float2(5.0, 16.5), float2(-2.0, 23.0), 3.2, 0.5);
    if (dd < d) { d = dd; col = violet; }
    dd = cap(q, float2(-2.0, 23.0), float2(-8.0, 21.5), 0.5, 0.2);
    if (dd < d) { d = dd; col = violet; }
    // The lantern hanging from the front of the broom.
    dd = cap(q, float2(16.0, 2.0), float2(16.0, -1.5), 0.2, 0.2);
    if (dd < d) { d = dd; col = violet; }
    dd = max(abs(q.x - 16.0) - 1.6, abs(q.y + 3.2) - 1.7);
    if (dd < d) { d = dd; col = float3(1.00, 0.70, 0.30) * 1.1; }
    return d;
}

// The vampire, about 41 cells long, flying to the right with his cape streaming out behind him.
float
vampire_shape(float2 q, float tt, out float3 col) {
    float3 cloth = float3(0.35, 0.28, 0.55);
    float d = 1.0e9;
    col = cloth;
    float dd;
    // The cape: from the shoulders, back and wider, with a ragged, wing-like edge that ripples.
    {
        float hh = clamp(0.50 * (4.0 - q.x), 0.0, 8.5) * (1.0 - 0.45 * smoothstep(-12.0, -23.0, q.x)) * (1.0 + 0.10 * sin(q.x * 1.3 + tt * 2.0));
        float cy = 1.5 - 0.10 * q.x;
        float edge = -22.0 - 2.6 * abs(sin(q.y * 0.8 + tt * 2.0)) - 1.5 * sin(tt * 1.3 + q.y * 0.3);
        float inside = max(abs(q.y - cy) - hh, max(q.x - 4.0, edge - q.x));
        dd = inside;
        if (dd < d) { d = dd; col = float3(0.62, 0.26, 0.90) * (0.65 + 0.25 * sin(q.y * 0.9 + tt)); }
    }
    // Body, legs trailing, the arms (one reaching forward) and the hands.
    dd = cap(q, float2(-6.0, 0.0), float2(5.0, 2.0), 2.8, 3.0);
    if (dd < d) { d = dd; col = cloth; }
    dd = cap(q, float2(-6.0, -0.5), float2(-16.0, -5.0), 1.4, 1.0);
    if (dd < d) { d = dd; col = cloth; }
    dd = cap(q, float2(-6.0, -1.5), float2(-15.0, -8.0), 1.4, 1.0);
    if (dd < d) { d = dd; col = cloth; }
    dd = cap(q, float2(5.0, 1.0), float2(15.0, 3.5), 1.0, 0.7);
    if (dd < d) { d = dd; col = cloth; }
    dd = cap(q, float2(2.0, -1.0), float2(8.0, -4.5), 0.9, 0.7);
    if (dd < d) { d = dd; col = cloth; }
    dd = length(q - float2(16.5, 3.8)) - 1.2;
    if (dd < d) { d = dd; col = float3(0.90, 0.88, 0.80); }
    dd = length(q - float2(8.5, -4.8)) - 1.0;
    if (dd < d) { d = dd; col = float3(0.90, 0.88, 0.80); }
    // The head: pale face, a pointed nose, slicked-back hair.
    dd = length(q - float2(9.0, 3.5)) - 2.6;
    if (dd < d) { d = dd; col = float3(0.92, 0.92, 0.84); }
    dd = length(q - float2(11.8, 3.2)) - 0.9;
    if (dd < d) { d = dd; col = float3(0.92, 0.92, 0.84); }
    dd = length(q - float2(8.0, 5.4)) - 2.4;
    if (dd < d) { d = dd; col = cloth; }
    dd = cap(q, float2(7.0, 6.0), float2(2.0, 5.0), 1.5, 0.5);
    if (dd < d) { d = dd; col = cloth; }
    return d;
}

// Small bright details of the vampire (eyes, fangs, shirt front, bow tie), on top of the shape.
float3
vampire_details(float2 q) {
    float3 c = float3(0.0);
    if (length(q - float2(10.2, 4.0)) < 0.8) c = float3(1.0, 0.05, 0.05);
    if (abs(q.x - 11.2) < 0.5 && q.y > 1.4 && q.y < 2.6) c = float3(1.0, 1.0, 0.95);
    if (q.x > 4.3 && q.x < 7.3 && q.y > -0.8 && q.y < 1.6) c = float3(0.85, 0.85, 0.80) * 0.8;
    if (abs(q.x - 6.6) < 1.5 && abs(q.y - 1.4) < 0.8) c = float3(0.95, 0.10, 0.20);
    return c;
}

// A bat with its wings up and down, 7 columns by 3 rows.
static const uint BAT_UP[3] = { 0x82000000u, 0xd6000000u, 0x7c000000u };
static const uint BAT_DOWN[3] = { 0x38000000u, 0xfe000000u, 0x82000000u };

// While a witch or a vampire is about, the sky turns eerie and the moon shows its face.
// x = the mist, which comes a few seconds before them and stays a few seconds after;
// y = the pumpkin face, only while one of them is in the sky.
float2
halloween_spook(uint ts, float fr) {
    float mist = 0.0, face = 0.0;
    for (int j = -1; j <= 1; j++) {
        uint t2 = j < 0 ? (ts >= 8u ? ts - 8u : 0u) : (j > 0 ? ts + 8u : ts);
        Event w = make_event(t2, fr, 120u, 0.6, 22.0, 8.0, 3101u);
        Event v = make_event(t2, fr, 180u, 0.5, 18.0, 6.0, 3202u);
        float mw = w.active ? event_env(w, 5.0) : 0.0;
        float mv = v.active ? event_env(v, 5.0) : 0.0;
        mist = max(mist, max(mw, mv));
        if (j == 0) face = max(w.active ? event_env(w, 1.5) : 0.0, v.active ? event_env(v, 1.5) : 0.0);
    }
    return float2(mist, face);
}

// Halloween: bats in a flock, now and then a witch on her broom and a vampire
// drifting across the sky. While they are about, a violet and green mist drifts low in the sky
// and bats circle round the moon (which laughs: see moon()).
float3
halloween(float2 p, float U, float W, float H, uint ts, float fr, float2 moon_c, float moon_R, float mist, float face) {
    float3 acc = float3(0.0);
    float2 cell = floor(p / U);
    float tt = float(ts % 3600u) + fr;

    if (mist > 0.0 && p.y < 0.62 * H) {
        float px = cell.x * U;
        float y = (cell.y * U) / H;
        float band = smoothstep(0.05, 0.22, y) * (1.0 - smoothstep(0.30, 0.62, y));
        float n1 = vnoise(px / (90.0 * U) + tt * 0.045 + y * 1.3, 8101u);
        float n2 = vnoise(px / (170.0 * U) - tt * 0.03, 8102u);
        float dens = smoothstep(0.30, 0.85, n1 * (0.6 + 0.8 * n2));
        float hue = vnoise(px / (260.0 * U) + tt * 0.02, 8103u);
        float3 mc = lerp(float3(0.45, 0.20, 0.75), float3(0.25, 0.75, 0.40), smoothstep(0.35, 0.75, hue));
        acc += mc * (0.09 * band * dens * mist);
    }

    // Bats circling the laughing moon.
    if (face > 0.0) {
        float2 cc = floor(moon_c / U);
        if (length(cell - cc) < moon_R * 2.6) {
            for (int i = 0; i < 6; i++) {
                float period = i % 3 == 0 ? 8.0 : (i % 3 == 1 ? 6.0 : 5.0);
                float ang = 6.2831853 * frac(tt / period) + float(i) * 1.0472;
                float rad = moon_R * (1.55 + 0.10 * float(i % 3)) + sin(tt * 2.0 + float(i)) * 1.5;
                float2 bp = floor(cc + float2(cos(ang) * rad, sin(ang) * rad * 0.85));
                float2 gb = cell - bp;
                int lx = int(gb.x) + 3;
                int row = 1 - int(gb.y);
                if (row < 0 || row > 2) continue;
                bool up = ((int(tt * 6.0) + i) & 1) == 0;
                if (spr(up ? BAT_UP[row] : BAT_DOWN[row], lx)) acc = float3(0.65, 0.40, 0.95) * (0.85 * face);
            }
        }
    }

    // The witch: she sways over the sky in slow waves, the broom tipping with them.
    Event w = make_event(ts, fr, 120u, 0.6, 22.0, 8.0, 3101u);
    if (w.active) {
        float u = w.lt / w.dur;
        bool left = rnd(w.h, 3u) < 0.5;
        float x0 = lerp(-50.0 * U, W + 50.0 * U, left ? 1.0 - u : u);
        float y0 = H * fly_y(lerp(WITCH_Y_MIN, WITCH_Y_MAX, rnd(w.h, 4u))) + 5.0 * U * sin(w.lt * 0.8);
        float2 g = cell - floor(float2(x0, y0) / U);
        if (abs(g.x) < 56.0 && g.y > -10.0 && g.y < 34.0) {
            float tilt = 0.30 * cos(w.lt * 0.8);                    // the way the path slopes
            float2 q = float2(left ? -g.x : g.x, g.y);
            float wave = sin(w.lt * 3.0);
            q = rot2(q, left ? tilt : -tilt);
            float3 pc;
            float d = witch_shape(q, wave, w.lt, pc);
            float env = event_env(w, 1.0);
            if (d < 0.0) {
                g_sil = max(g_sil, env);
                acc = pc * (d > -1.0 ? 0.9 : 0.12) * env;
            } else if (length(q - float2(16.0, -3.2)) < 9.0) {
                acc += float3(1.0, 0.62, 0.25) * (0.22 * exp(-dot(q - float2(16.0, -3.2), q - float2(16.0, -3.2)) / 14.0)) * env;   // the lantern's glow
            }
            // A few violet sparks fall from the broom.
            if (q.x < -30.0 && q.x > -56.0 && q.y >= -3.0 && q.y <= 5.0) {
                float fade = 1.0 + (q.x + 30.0) / 26.0;
                uint hs = hash3(uint(int(cell.x) + 4096), uint(int(cell.y) + 4096), uint(w.lt * 6.0) + 6100u);
                if (rnd(hs, 0u) < 0.10 * fade) acc = lerp(float3(0.70, 0.40, 1.0), float3(1.0, 0.62, 0.25), rnd(hs, 1u)) * fade * env;
            }
        }
    }

    // The vampire, slower, in a long glide with his cape flowing out behind.
    Event v = make_event(ts, fr, 180u, 0.5, 18.0, 6.0, 3202u);
    if (v.active) {
        float u = v.lt / v.dur;
        bool left = rnd(v.h, 3u) < 0.5;
        float x0 = lerp(-46.0 * U, W + 46.0 * U, left ? 1.0 - u : u);
        float y0 = H * fly_y(lerp(VAMPIRE_Y_MIN, VAMPIRE_Y_MAX, rnd(v.h, 4u))) + 3.0 * U * sin(v.lt * 1.3);
        float2 g = cell - floor(float2(x0, y0) / U);
        if (abs(g.x) < 52.0 && abs(g.y) < 30.0) {
            float tilt = 0.22 + 0.10 * cos(v.lt * 1.3);
            float2 q = float2(left ? -g.x : g.x, g.y);
            q = rot2(q, left ? tilt : -tilt);
            float3 vc;
            float d = vampire_shape(q, v.lt, vc);
            float env = event_env(v, 1.5);
            if (d < 0.0) {
                g_sil = max(g_sil, env);
                float3 c = vc * (d > -1.0 ? 0.9 : 0.14);
                float3 det = vampire_details(q);
                if (max(det.r, max(det.g, det.b)) > 0.0) c = det;
                acc += c * env;
            }
        }
    }

    // The bats: six of them, a little apart from each other.
    Event b = make_event(ts, fr, 60u, 0.75, 15.0, 10.0, 3303u);
    if (b.active) {
        bool left = rnd(b.h, 3u) < 0.5;
        for (uint i = 0u; i < 6u; i++) {
            float lt = b.lt - 2.0 * rnd(b.h, 10u + i);
            float u = lt / (b.dur - 2.0);
            if (u < 0.0 || u > 1.0) continue;
            float x = lerp(-8.0 * U, W + 8.0 * U, left ? 1.0 - u : u);
            float y = H * fly_y(lerp(BAT_Y_MIN, BAT_Y_MAX, rnd(b.h, 20u + i))) + sin(lt * 3.0 + float(i) * 2.0) * 4.0 * U;
            float2 g = cell - floor(float2(x, y) / U);
            int lx = int(g.x) + 3;
            int row = 1 - int(g.y);
            if (row < 0 || row > 2) continue;
            bool up = ((int(lt * 6.0) + int(i)) & 1) == 0;
            if (spr(up ? BAT_UP[row] : BAT_DOWN[row], lx)) acc = float3(0.65, 0.40, 0.95) * 0.85;
        }
    }
    return acc;
}

// ---------------------------------------------------------------------------
// Summer
// ---------------------------------------------------------------------------

// A fireworks festival: a big shell every 1.1 s for a couple of minutes, then a
// finale of shells one after another.
float3
fireworks_festival(float2 p, float U, float W, float H, uint ts, float fr) {
    Event e = make_event(ts, fr, FESTIVAL_SLOT, FESTIVAL_CHANCE, 150.0, 60.0, 8181u);
    if (!e.active) return float3(0.0);
    // No shell is launched in the last seconds, so the last ones have time to open and die
    // before the event ends (otherwise they would vanish all at once).
    float finale_at = e.dur - (GRAND_RISE + GRAND_LIFE) - FINALE_SECONDS;
    float3 acc = float3(0.0);

    float k0 = floor(e.lt / GRAND_INTERVAL);
    for (int j = 0; j < 5; j++) {
        float k = k0 - float(j);
        if (k < 0.0 || k * GRAND_INTERVAL >= finale_at) continue;
        acc += burst_grand(p, U, W, H, e.lt - k * GRAND_INTERVAL, hash2(e.h, uint(k) + 300u), 1.0);
    }
    if (e.lt >= finale_at) {
        // The finale: smaller shells, one after another, so the sky is full.
        float tf = e.lt - finale_at;
        float f0 = floor(tf / 0.4);
        for (int j = 0; j < 11; j++) {
            float k = f0 - float(j);
            if (k < 0.0 || k * 0.4 >= FINALE_SECONDS) continue;
            acc += burst_grand(p, U, W, H, tf - k * 0.4, hash2(e.h, uint(k) + 9000u), 0.75);
        }
    }
    return acc;
}

// A meteor shower: for a few minutes shooting stars keep coming, all from the
// same direction, thinning out at both ends.
float3
meteor_shower(float2 p, float U, float W, float H, uint ts, float fr) {
    Event e = make_event(ts, fr, METEOR_SLOT, METEOR_CHANCE, 150.0, 60.0, 6161u);
    if (!e.active) return float3(0.0);
    float env = event_env(e, 20.0);
    float sgn = rnd(e.h, 7u) < 0.5 ? -1.0 : 1.0;
    float ang = 0.20 + 0.25 * rnd(e.h, 8u);
    float k0 = floor(e.lt / METEOR_INTERVAL);
    float3 acc = float3(0.0);
    for (int j = 0; j < 3; j++) {
        float k = k0 - float(j);
        if (k < 0.0) continue;
        uint hm = hash2(e.h, uint(k) + 500u);
        if (rnd(hm, 9u) > env) continue;   // thin out while it starts and ends
        acc += streak(p, U, W, H, hm, e.lt - k * METEOR_INTERVAL, sgn, ang);
    }
    return acc;
}

// Fireflies: slow warm-green lights that drift low over the ground and blink.
// Every cell of 34 by 34 scene pixels may hold one. They stay in the lowest part
// of the window, in front of the skyline. The motion repeats every 600 s.
float3
fireflies(float2 p, float U, float H, uint ts, float fr, float vis) {
    float CELL = 34.0;
    float2 g = floor(p / U);
    float2 cell = floor(g / CELL);
    if ((cell.y + 1.0) * CELL * U > FIREFLY_Y_MAX * H) return float3(0.0);
    uint hc = hash3(uint(int(cell.x) + 1024), uint(int(cell.y) + 1024), 8800u);
    if (rnd(hc, 0u) > FIREFLY_DENSITY) return float3(0.0);

    float t = float(ts % 600u) + fr;
    float w = 0.0104720;   // one turn per 600 s
    float k1 = 20.0 + floor(20.0 * rnd(hc, 1u));
    float k2 = 20.0 + floor(20.0 * rnd(hc, 2u));
    float2 base = float2(12.0 + 10.0 * rnd(hc, 3u), 12.0 + 10.0 * rnd(hc, 4u));
    float2 pos = cell * CELL + base
               + float2(sin(t * w * k1 + 6.2832 * rnd(hc, 5u)) * 10.0,
                        sin(t * w * k2 + 6.2832 * rnd(hc, 6u)) * 6.0);
    float2 d = g - floor(pos);
    float bk = 150.0 + floor(150.0 * rnd(hc, 7u));   // a blink every 2 to 4 s
    float on = smoothstep(0.2, 0.9, sin(t * w * bk + 6.2832 * rnd(hc, 8u)));
    float a = 0.0;
    if (d.x == 0.0 && d.y == 0.0) a = 1.0;
    else if (abs(d.x) + abs(d.y) == 1.0) a = 0.25;
    return FIREFLY_COLOR * (a * on * vis);
}

// ---------------------------------------------------------------------------
// Scene: the sea
// ---------------------------------------------------------------------------

// The horizon, in pixels, snapped to the scene grid.
float
sea_horizon(float H, float U) {
    return floor(SEA_HORIZON * H / U) * U;
}

// A light on the far shore. Every 2 scene pixels along the horizon may hold one,
// in patches like small towns. It sits row (0 to 3) scene pixels above the horizon.
struct ShoreLight {
    float3 col;    // zero if there is no light, or it is not on yet
    float row;
    float len;     // how far its reflection reaches into the water, scene pixels
};

ShoreLight
shore_light(float col, float lh_col, float growth, uint tq) {
    ShoreLight l;
    l.col = float3(0.0);
    l.row = 0.0;
    l.len = 0.0;
    if (abs(col - lh_col) < 8.0) return l;
    uint h = hash2(uint(int(col) + 4096), 5151u);
    float patch = vnoise(col / 30.0, 5152u);
    if (rnd(h, 0u) > 0.75 * smoothstep(0.40, 0.65, patch)) return l;
    // They come on one by one, like the first stars, and shimmer a little.
    float join = saturate((growth - rnd(h, 2u) * 0.95) * 8.0);
    float shim = 0.65 + 0.35 * rnd(hash2(h, tq / 2u), 0u);
    l.col = lerp(float3(1.0, 0.78, 0.40), float3(0.85, 0.90, 1.0), step(0.8, rnd(h, 3u))) * (join * shim * 0.9);
    l.row = floor(rnd(h, 1u) * 4.0);
    l.len = 5.0 + 8.0 * rnd(h, 4u) + 2.0 * l.row;
    return l;
}

// Column (in scene pixels) of the lighthouse: on the left or the right, new every round.
float
lighthouse_gx(float W, float U, uint round_n) {
    float side = rnd(hash2(round_n, 4747u), 0u) < 0.5 ? 0.14 : 0.86;
    return 2.0 * floor(side * W / (2.0 * U));
}

// The lamp flashes when the beam comes round to face you: once every 12 seconds.
float
lighthouse_phase(uint ts, float fr) {
    return 6.2831853 * (float(ts % 12u) + fr) / 12.0;
}

// A blue whale far out. It surfaces a few times: a low back, a thin straight spout, and
// at the end of the last time a glimpse of its flukes. Very rarely it leaps clear of the
// water. The body is a very faint blue-grey, as if lit by the stars. g is the scene
// pixel, gh the horizon row.
float3
whale(float2 g, float gh, float W, float U, uint ts, float fr, float act, uint tq) {
    Event e = make_event(ts, fr, WHALE_SLOT, WHALE_CHANCE, 62.0, 20.0, 7373u);
    if (!e.active) return float3(0.0);
    float env = event_env(e, 3.0) * act;
    bool jumps = rnd(e.h, 7u) < WHALE_JUMP_CHANCE;
    float wgx = floor(W * (0.20 + 0.60 * rnd(e.h, 3u)) / U);
    float S = max(WHALE_SCALE, 1.0);                             // one whale pixel is S scene pixels
    float wy = gh - 1.0 - S * (6.0 + floor(6.0 * rnd(e.h, 4u)));   // the waterline, well in front of the horizon
    float dir = rnd(e.h, 5u) < 0.5 ? -1.0 : 1.0;                // which way it faces
    float dx = floor((g.x - wgx) / S);
    float rel = floor((g.y - wy) / S);                          // rows above the waterline, in whale pixels
    float ax = dx * dir;                                        // along the whale, the head at the + end
    float3 body = float3(0.11, 0.15, 0.22);
    float3 mist = float3(0.75, 0.85, 1.00);
    float3 acc = float3(0.0);
    // How much of the moon's light reaches it: more on the side that faces the moon.
    float whale_lit = g_whale_moon * (0.75 + 0.25 * clamp((g_moon_gx - g.x) * dir / 40.0, -1.0, 1.0));
    mist = lerp(mist, moon_colour(), 0.35 * saturate(g_whale_moon));

    // Surfacing: every 11 s it comes up, blows and goes down again.
    float T = 11.0;
    float lt0 = e.lt - 4.0;
    float ncyc = jumps ? 3.0 : 4.0;
    if (lt0 >= 0.0) {
        float c = floor(lt0 / T);
        float tc = lt0 - c * T;
        if (c < ncyc && tc < 7.5) {
            float vis = smoothstep(0.0, 1.2, tc) * (1.0 - smoothstep(4.0, 5.2, tc));
            // The back, a low arc, with a small fin far behind it.
            float hb = floor(2.5 * pow(max(0.0, 1.0 - (ax / 13.0) * (ax / 13.0)), 0.7) * vis + 0.5);
            if (abs(ax) <= 13.0 && rel >= 1.0 && rel <= hb) {
                // Mottled, like the real skin.
                acc += body * ((rel == hb ? 1.5 : 1.0) * (0.80 + 0.40 * rnd(hash3(uint(int(dx) + 4096), uint(int(rel) + 64), 7700u), 0u)));
                // The moon silvers the wet back: a thin rim along the top, and a few glints.
                if (rel == hb) {
                    uint hg = hash3(uint(int(dx) + 4096), uint(c), tq / 3u + 7800u);
                    acc += moon_colour() * (whale_lit * (0.30 + 0.45 * step(0.7, rnd(hg, 0u))));
                }
            }
            float hf = floor(2.0 * vis * smoothstep(0.8, 1.8, tc) + 0.5);
            if (ax >= -17.0 && ax <= -15.0 && rel >= 1.0 && rel <= hf) acc += body;   // the small dorsal fin, far back
            // The spout: thin, straight and tall, then it thins out to mist.
            float tsp = tc - 0.5;
            if (tsp > 0.0 && tsp < 3.4) {
                float hs = 14.0 * (1.0 - exp(-tsp * 3.5));
                float spread = 0.5 + 0.10 * rel;
                float fade = 1.0 - smoothstep(1.6, 3.2, tsp);
                float ox = ax - 8.0;
                if (rel >= 2.0 && rel <= hs && abs(ox) <= spread) {
                    uint hm = hash3(uint(int(g.x) + 4096), uint(int(g.y) + 4096), tq + 7400u);
                    if (rnd(hm, 0u) < 0.8 * fade) acc += mist * ((0.55 + 0.6 * saturate(g_whale_moon)) * fade * (1.0 - 0.3 * rel / 14.0));
                }
            }
            // At the end of the last time up, the flukes lift and slide under.
            if (c == ncyc - 1.0 && tc >= 5.0) {
                float fl = floor(3.5 * sin(3.14159265 * saturate((tc - 5.0) / 2.5)));
                float af = abs(ax + 21.0);
                if (rel >= 1.0 && rel <= fl && af >= 1.5 && af <= 5.0) acc += body * 1.2 + moon_colour() * (whale_lit * (rel == fl ? 0.7 : 0.0));
            }
        }
    }

    // The leap, between the second and the third time up.
    const float WLX = 34.0;   // how far the leap carries it, and how high it goes, in whale pixels
    const float WLY = 29.0;
    if (jumps) {
        float jt = 23.0;
        float jlen = 3.2;
        float tj = e.lt - jt;
        if (tj >= -0.2 && tj <= jlen + 3.0) {
            // The body follows the curved path of its head, so it bends along the arc: head up on the
            // way out, tail trailing, head down on the way in. Long flippers open at the top.
            const float BODY = 0.46;
            float sh = tj / jlen;
            if (sh >= 0.0 && sh < 1.0 + BODY && rel >= 1.0) {
                float2 q = float2(dx, rel);
                float best = 1.0e9;
                for (int j = 0; j < 10; j++) {
                    float s0 = sh - BODY * float(j) / 10.0;
                    float s1 = sh - BODY * float(j + 1) / 10.0;
                    float2 p0 = float2(WLX * dir * s0, WLY * 4.0 * s0 * (1.0 - s0));
                    float2 p1 = float2(WLX * dir * s1, WLY * 4.0 * s1 * (1.0 - s1));
                    float2 ab = p0 - p1;
                    float tt2 = saturate(dot(q - p1, ab) / max(dot(ab, ab), 1.0e-4));
                    float dd = length(q - (p1 + ab * tt2));
                    float sa = (float(9 - j) + tt2) / 10.0;      // 0 at the tail, 1 at the head
                    float2 nrm = normalize(ab);
                    float2 prp = float2(-nrm.y, nrm.x) * (nrm.x >= 0.0 ? 1.0 : -1.0);   // up
                    float radius = 0.6 + 3.0 * pow(sin(3.14159265 * saturate(sa * 0.92 + 0.04)), 0.9);
                    if (sa < 0.10) radius = max(radius, 4.2 * smoothstep(0.0, 0.04, sa) * (1.0 - smoothstep(0.04, 0.10, sa)) + 0.5);   // the flukes
                    if (dot(q - (p1 + ab * tt2), prp) > 0.0) radius += 1.5 * saturate(1.0 - abs(sa - 0.22) / 0.05);                     // the small dorsal fin
                    best = min(best, dd - radius);
                }
                // The long flippers, from behind the head, swept back.
                float sf = sh - BODY * 0.38;
                float2 f0 = float2(WLX * dir * sf, WLY * 4.0 * sf * (1.0 - sf));
                float2 fb = float2(WLX * dir * (sf + 0.02), WLY * 4.0 * (sf + 0.02) * (1.0 - (sf + 0.02)));
                float2 fn = normalize(fb - f0);
                float2 fp = float2(-fn.y, fn.x) * (fn.x >= 0.0 ? 1.0 : -1.0);
                float2 tipU = f0 - fn * 7.0 + fp * 13.0;
                float2 tipL = f0 - fn * 5.0 - fp * 9.0;
                float2 pa = q - f0;
                float2 ba = tipU - f0;
                float hh = saturate(dot(pa, ba) / dot(ba, ba));
                best = min(best, length(pa - ba * hh) - lerp(1.2, 0.45, hh));
                ba = tipL - f0;
                hh = saturate(dot(pa, ba) / dot(ba, ba));
                best = min(best, length(pa - ba * hh) - lerp(1.0, 0.40, hh));
                // Mottled, like the real skin; the belly (the lower side of the body) a little paler.
                float mott = 0.82 + 0.36 * rnd(hash3(uint(int(floor(q.x * 0.7)) + 4096), uint(int(floor(q.y * 0.7)) + 4096), 7710u), 0u);
                if (best < 0.0) acc += body * mott * 1.4 + moon_colour() * (whale_lit * 0.6 * smoothstep(-1.2, -0.2, best));
            }

            // Spray where it leaves the water, and a big splash where it comes down.
            for (int k = 0; k < 2; k++) {
                float tsx = k == 0 ? tj + 0.2 : tj - jlen;
                float cx = k == 0 ? 0.0 : WLX * dir;
                float hmax = (k == 0 ? 9.0 : 18.0) * (1.0 - exp(-max(tsx, 0.0) * 4.0));
                float wdt = (k == 0 ? 3.0 : 4.0) + (k == 0 ? 6.0 : 12.0) * max(tsx, 0.0);
                float fade = 1.0 - smoothstep(0.8, 2.0, tsx);
                float px = dx - cx;
                if (tsx > 0.0 && rel >= 0.0 && abs(px) <= wdt && rel <= hmax * (1.0 - (px / wdt) * (px / wdt))) {
                    uint hm = hash3(uint(int(g.x) + 4096), uint(int(g.y) + 4096), tq + 7500u + uint(k));
                    if (rnd(hm, 0u) < 0.45 * fade) acc += mist * (0.9 * fade);
                }
                // Rings spreading over the water where it came down.
                if (k == 1 && tsx > 0.0 && tsx < 3.0 && rel <= 0.0 && rel > -6.0) {
                    float rx = 3.0 + 14.0 * tsx;
                    float ry = rx * 0.28;
                    float ex = px / rx;
                    float ey = rel / ry;
                    float ring = ex * ex + ey * ey;
                    uint hm = hash3(uint(int(g.x) + 4096), uint(int(g.y) + 4096), tq + 7600u);
                    if (abs(ring - 1.0) < 0.12 && rnd(hm, 0u) < 0.8) acc += float3(0.50, 0.65, 0.95) * (0.5 * (1.0 - tsx / 3.0));
                }
            }
        }
    }
    return acc * env;
}

// A pod of dolphins far out: three to five of them leap in shallow arcs one after another,
// heading the same way. Each is a small dark shape with a thin rim of moonlight; the spray
// and the rings on the water are white and blue like the whale's.
float3
dolphins(float2 g, float gh, float W, float U, uint ts, float fr, float act, uint tq) {
    Event e = make_event(ts, fr, DOLPHIN_SLOT, DOLPHIN_CHANCE, 34.0, 10.0, 8383u);
    if (!e.active) return float3(0.0);
    // Never with the whale.
    Event ew = make_event(ts, fr, WHALE_SLOT, WHALE_CHANCE, 62.0, 20.0, 7373u);
    if (ew.active) return float3(0.0);
    float env = event_env(e, 3.0) * act;
    float dir = rnd(e.h, 5u) < 0.5 ? -1.0 : 1.0;
    float wgx = floor(W * (0.30 + 0.40 * rnd(e.h, 3u)) / U);
    int n = 3 + int(floor(3.0 * rnd(e.h, 6u)));
    const float P = 2.3;      // seconds from one leap to the next
    const float A = 26.0;     // how far one leap carries it, in scene pixels
    float3 body = float3(0.20, 0.26, 0.38);
    float3 mist = lerp(float3(0.75, 0.85, 1.00), moon_colour(), 0.35 * saturate(g_whale_moon));
    float3 acc = float3(0.0);
    for (int i = 0; i < 5; i++) {
        if (i >= n) break;
        uint hi = hash2(e.h, 100u + uint(i));
        float delay = 0.5 + 0.45 * float(i) + 0.4 * rnd(hi, 0u);
        float lt = e.lt - delay;
        if (lt < 0.0) continue;
        float c = floor(lt / P);
        if (c >= 3.0) continue;
        float u = (lt - c * P) / P;
        float wy = gh - 1.0 - (4.0 + floor(9.0 * rnd(hi, 1u)));        // the waterline of this one
        float xs = wgx - dir * 40.0 + (rnd(hi, 2u) - 0.5) * 14.0 + dir * A * c;
        float hmax = 9.0 + 5.0 * rnd(hi, 3u);
        float xe = xs + dir * A * 0.9;
        float lit = g_whale_moon * (0.75 + 0.25 * clamp((g_moon_gx - g.x) * dir / 40.0, -1.0, 1.0));
        // In the air for the first part of the time, then under the water again. The body follows
        // the same curved path as the head, so it bends along the arc: head up on the way out,
        // head down on the way in, the tail trailing behind in the same curve.
        const float BODY = 0.33;                 // the body's length, as a share of the leap
        float sh = u / 0.45;                     // where the head is on the arc (0 = leaves the water, 1 = back in)
        if (sh < 1.0 + BODY && abs(g.x - (xs + dir * A * 0.45)) < 40.0 && g.y > wy && g.y < wy + hmax + 6.0) {
            float best = 1.0e9;
            float bsa = 0.0;
            float2 bprp = float2(0.0, 1.0);
            float bdd = 0.0;
            for (int j = 0; j < 8; j++) {
                float s0 = sh - BODY * float(j) / 8.0;
                float s1 = sh - BODY * float(j + 1) / 8.0;
                float2 p0 = float2(xs + dir * A * 0.9 * s0, wy + hmax * 4.0 * s0 * (1.0 - s0));
                float2 p1 = float2(xs + dir * A * 0.9 * s1, wy + hmax * 4.0 * s1 * (1.0 - s1));
                float2 ab = p0 - p1;
                float tt2 = saturate(dot(g - p1, ab) / max(dot(ab, ab), 1.0e-4));
                float dd = length(g - (p1 + ab * tt2));
                float sa = (float(7 - j) + tt2) / 8.0;
                // Slim: a long, tapering body, a small dorsal fin and a flared tail.
                float radius = 0.45 + 1.05 * pow(sin(3.14159265 * saturate(sa * 0.95 + 0.05)), 0.8);
                float2 nrm = normalize(ab);
                float2 prp = float2(-nrm.y, nrm.x) * (nrm.x >= 0.0 ? 1.0 : -1.0);
                if (dot(g - (p1 + ab * tt2), prp) > 0.0) radius += 1.3 * saturate(1.0 - abs(sa - 0.42) / 0.07);
                radius = max(radius, sa < 0.10 ? 1.5 * (1.0 - sa / 0.10) * smoothstep(0.0, 0.03, sa) + 0.3 : 0.0);
                float margin = dd - radius;
                if (margin < best) { best = margin; bdd = dd; bsa = radius; }
            }
            if (best < 0.0) acc += body + moon_colour() * (lit * 0.9 * smoothstep(-1.0, -0.2, best));
        }
        // Spray where it leaves the water and where it comes back in, and a ring that spreads.
        for (int k = 0; k < 2; k++) {
            float tsx = k == 0 ? u * P : (u - 0.45) * P;
            float cx = k == 0 ? xs : xe;
            if (tsx <= 0.0 || tsx > 1.6) continue;
            float hmx = 6.0 * (1.0 - exp(-tsx * 5.0));
            float wdt = 2.0 + 4.5 * tsx;
            float fade = 1.0 - smoothstep(0.5, 1.4, tsx);
            float px = g.x - cx;
            if (g.y >= wy && abs(px) <= wdt && g.y - wy <= hmx * (1.0 - (px / wdt) * (px / wdt))) {
                uint hm = hash3(uint(int(g.x) + 4096), uint(int(g.y) + 4096), tq + 8400u + uint(k));
                if (rnd(hm, 0u) < 0.55 * fade) acc += mist * (1.0 * fade);
            }
            if (k == 1 || tsx < 0.8) {
                float rx = 2.0 + 7.0 * tsx;
                float ry = rx * 0.3;
                float ex = px / rx;
                float ey = (g.y - wy) / ry;
                float ring = ex * ex + ey * ey;
                uint hm = hash3(uint(int(g.x) + 4096), uint(int(g.y) + 4096), tq + 8500u);
                if (g.y <= wy && abs(ring - 1.0) < 0.15 && rnd(hm, 0u) < 0.8) acc += float3(0.50, 0.65, 0.95) * (0.60 * (1.0 - tsx / 1.6));
            }
        }
    }
    return acc * env;
}

// Everything that goes off high in the sky and should also show in the water:
// every kind of fireworks, and the Valentine heart.
float3
sky_show(float2 p, float U, float W, float H, uint ts, float fr) {
    float3 acc = float3(0.0);
    Event e = make_event(ts, fr, FIREWORKS_SLOT, FIREWORKS_CHANCE, 40.0, 0.0, 4545u);
    if (SHOW_FIREWORKS && e.active) acc += fireworks(p, U, W, H, e.lt, e.h);
    if (SEASON == 2) acc += new_year_fireworks(p, U, W, H, ts, fr);
    if (SEASON == 3) acc += valentine(p, U, W, H, ts, fr) + heart_stars(p, U, W, H, ts, fr) + heart_meteors(p, U, W, H, ts, fr);
    if (SEASON == 8) acc += fireworks_festival(p, U, W, H, ts, fr);
    return acc;
}

// Below the horizon: the water, the stars and the moon in it, the lights of the far shore,
// the lighthouse lamp, the wind on the water and the whale.
float3
sea_water(float2 p, float U, float W, float H, uint ts, float fr,
          float sg, float bg, float beacon_on, float act, float2 mc, float mstr, float sdim,
          float mR, float rain, float sky_clear, uint round_n) {
    float gh = sea_horizon(H, U) / U;
    float2 g = floor(p / U);
    float d = gh - 1.0 - g.y;                 // rows below the horizon, 0 = the first one
    uint tq = ts * 4u + uint(fr * 4.0);        // a new random picture every quarter second
    float3 acc = float3(0.0);

    // Thunder lights the water as it lights the sky above.
    float3 th = float3(0.0);
    if (SHOW_THUNDER && rain > 0.0) th = thunder(float2(p.x, (gh + (gh - g.y)) * U), W, H, ts, fr, rain);
    float flashn = saturate(th.z / (THUNDER_COLOR.z * THUNDER_BRIGHTNESS));
    acc += th * 0.6;

    // The water itself: a faint glow of sky near the horizon that dies away below.
    acc += float3(0.05, 0.09, 0.20) * (0.35 * exp(-d / 14.0) * sg);

    // Glints on the waves: short dashes, bigger and more of them the nearer they are.
    {
        float sx = floor(g.x / 3.0);
        uint hw = hash3(uint(int(sx) + 4096), uint(int(g.y) + 4096), tq / 2u + 5400u);
        float dens = 0.020 * (1.0 + d / 12.0) * (1.0 + 3.0 * flashn);
        if (rnd(hw, 0u) < dens * sg) acc += float3(0.45, 0.60, 0.95) * ((0.10 + 0.15 * rnd(hw, 1u)) * (1.0 + 5.0 * flashn));
    }

    // The wind: gusts drift over the water, and inside them short pale dashes run downwind.
    {
        float tw = float(ts % 3600u) + fr;
        float gust = smoothstep(0.55, 0.85, vnoise(g.x / 45.0 - tw * 0.10, 6300u + uint(max(d, 0.0) / 6.0)));
        gust *= 0.5 + 0.5 * vnoise(tw * 0.05, 6301u);
        if (gust > 0.0) {
            uint hr = hash2(uint(int(g.y) + 4096), 6302u);
            float xr = g.x - floor(tw * (5.0 + 5.0 * rnd(hr, 0u)));
            float seg = floor(xr / 5.0);
            uint hs = hash3(uint(int(seg) + 4096), uint(int(g.y) + 4096), 6303u);
            if (rnd(hs, 0u) < 0.30 && frac(xr / 5.0) < 0.8)
                acc += float3(0.50, 0.65, 0.95) * ((0.06 + 0.05 * rnd(hs, 1u)) * (1.0 + d / 20.0) * gust * sg);
        }
    }

    // The stars in the water. Each reflection is a short vertical streak and wobbles
    // sideways with the ripples, so a new star shows up in the sea as it does in the sky.
    {
        float t = float(ts % 60u) + fr;
        float off = U * floor(1.5 * sin(t * 1.9 + g.y * 0.8) + 0.5);
        float gy2 = 2.0 * gh - 1.0 - g.y;       // the row of the sky that is mirrored here
        float3 refl = float3(0.0);
        for (int k = -1; k <= 1; k++) {
            float yy = gy2 + float(k);
            if (yy < gh) continue;
            float2 pr = float2(p.x + off, (yy + 0.5) * U);
            refl = max(refl, star_at(pr, U, H, ts, fr, sg));
            refl = max(refl, star_at(pr + float2(137.0, 59.0), U, H, ts, fr, sg) * 0.7);
        }
        acc += refl * (0.45 * sdim);
    }

    // Fireworks and the Valentine heart in the water: the sky above is mirrored, stretched to
    // twice the height, and wobbles sideways with the ripples. The big shells light the water.
    if (sky_clear > 0.0) {
        float t = float(ts % 60u) + fr;
        float off = U * floor(1.5 * sin(t * 2.3 + g.y * 0.7) + 0.5);
        float py = (gh + (gh - g.y) * 2.0 + 0.5) * U;
        acc += sky_show(float2(p.x + off, py), U, W, H, ts, fr) * (0.40 * sky_clear);
    }

    // The moon's path: glints that crowd under the moon and spread out towards you.
    if (mstr > 0.0) {
        float dxn = abs(p.x - mc.x) / U;
        float ms = mR / 8.0;                      // a bigger moon makes a wider path
        float half_w = min((3.0 + 0.5 * d) * ms, 30.0 * ms);
        float sx = floor(g.x / 2.0);
        uint hm = hash3(uint(int(sx) + 4096), uint(int(g.y) + 4096), tq + 7700u);
        float gauss = exp(-dxn * dxn / (half_w * half_w * 0.5));
        float pm = mstr * MOON_PATH_BRIGHTNESS;
        if (rnd(hm, 0u) < gauss * 0.45) acc += moon_colour() * (pm * (0.35 + 0.65 * rnd(hm, 1u)));
        acc += moon_colour() * (pm * 0.05 * gauss);
    }

    // The lights of the far shore, and their reflections.
    float lh_gx = lighthouse_gx(W, U, round_n);
    if ((int(g.x) & 1) == 0 && d >= 0.0) {
        ShoreLight sl = shore_light(g.x * 0.5, lh_gx * 0.5, bg, tq);
        if (any(sl.col > 0.0) && d < sl.len) {
            uint hr = hash3(uint(int(g.x * 0.5) + 4096), uint(d), tq + 6600u);
            float fade = 1.0 - d / sl.len;
            if (rnd(hr, 0u) < 0.75 * fade) acc += sl.col * (0.6 * fade);
        }
    }

    // The lighthouse lamp in the water, flashing with the lamp.
    if (SHOW_FLASHER && g.x >= lh_gx && g.x <= lh_gx + 1.0 && d >= 0.0 && d < 16.0) {
        float flash = pow(max(sin(lighthouse_phase(ts, fr)), 0.0), 12.0);
        uint hr = hash3(uint(g.x), uint(d), tq + 6700u);
        float fade = 1.0 - d / 16.0;
        if (rnd(hr, 0u) < 0.8 * fade) acc += float3(1.0, 0.92, 0.70) * (beacon_on * (0.15 + 0.85 * flash) * fade);
    }

    if (SHOW_WHALE) acc += whale(g, gh, W, U, ts, fr, act, tq) + dolphins(g, gh, W, U, ts, fr, act, tq);

    return acc;
}

// Above the horizon: the shore lights, the lighthouse with its turning beam.
float3
sea_shore(float2 p, float U, float W, float H, uint ts, float fr, float bg, float beacon_on, float act, uint round_n) {
    float gh = sea_horizon(H, U) / U;
    float2 g = floor(p / U);
    float r = g.y - gh;                        // rows above the horizon
    uint tq = ts * 4u + uint(fr * 4.0);
    float3 acc = float3(0.0);
    float lh_gx = lighthouse_gx(W, U, round_n);
    if (SHOW_WHALE) acc += whale(g, gh, W, U, ts, fr, act, tq) + dolphins(g, gh, W, U, ts, fr, act, tq);

    if (r >= 0.0 && r < 4.0 && (int(g.x) & 1) == 0) {
        ShoreLight sl = shore_light(g.x * 0.5, lh_gx * 0.5, bg, tq);
        if (sl.row == r) acc += sl.col;
    }

    if (SHOW_FLASHER) {
        float phi = lighthouse_phase(ts, fr);
        float flash = pow(max(sin(phi), 0.0), 12.0);
        float dxl = g.x - lh_gx;
        float tower_on = smoothstep(0.2, 0.6, bg);
        // The tower, dim, with the lamp on top.
        if (dxl >= 0.0 && dxl <= 1.0 && r >= 0.0 && r < 10.0) acc += float3(0.30, 0.28, 0.25) * tower_on;
        if (dxl >= 0.0 && dxl <= 1.0 && r >= 10.0 && r < 12.0) acc += float3(1.0, 0.92, 0.70) * (beacon_on * (0.35 + 0.65 * flash));
        // A glow round the lamp when the beam faces you.
        float2 lamp = float2((lh_gx + 1.0) * U, (gh + 10.5) * U);
        float dist = length(p - lamp) / U;
        acc += float3(1.0, 0.92, 0.70) * (beacon_on * flash * 0.9 * (1.0 - smoothstep(0.0, 9.0, dist)));
        // The beam itself, a long thin wedge that sweeps out to one side, then the other.
        float c = cos(phi);
        if (abs(c) > 0.04 && p.y >= lamp.y - 2.0 * U) {
            float dirx = c > 0.0 ? 1.0 : -1.0;
            float dx = (p.x - lamp.x) * dirx;
            float Lb = 0.6 * W;
            if (dx > 0.0 && dx < Lb) {
                float wd = 1.5 * U + 0.025 * dx;
                float ydist = abs(p.y - (lamp.y + 0.06 * dx));
                float s = sin(phi);
                float b = (1.0 - smoothstep(0.25 * wd, wd, ydist)) * pow(1.0 - dx / Lb, 1.3)
                        * pow(1.0 - abs(s), 1.5) * (s > 0.0 ? 0.9 : 0.5);
                acc += float3(1.0, 0.95, 0.75) * (b * 0.22 * beacon_on);
            }
        }
    }
    return acc;
}

// ---------------------------------------------------------------------------
// Scene 4: the highway. A far, low skyline, and an elevated road in front with
// a stream of lights. All sizes below are in scene pixels (rows and columns).
// ---------------------------------------------------------------------------

static const float HW_BASE_ROWS = 30.0;      // the skyline stands on this row
static const float HW_SKY_SCALE = 0.55;      // the skyline is lower than the city's
static const float HW_STAR_DIM = 0.45;       // light pollution takes most of the stars
static const float HW_LAMP_SPACING = 64.0;
static const float HW_LAMP_ROWS = 38.0;      // height of the lamp heads
static const float HW_ROW_FAR = 23.0;        // four lanes, from the top: slow vehicles going left,
static const float HW_ROW_TRUCK = 19.0;      // fast cars going left,
static const float HW_ROW_FASTR = 15.0;      // fast cars going right (and the police car),
static const float HW_ROW_NEAR = 10.0;       // slow vehicles going right
static const float HW_SLOT = 120.0;           // a vehicle slot, in columns
static const float HW_GLOW_ROOM = 40.0;      // room kept free in front of a vehicle for its glow
static const float HW_TRAIL_MAX = 24.0;      // the longest light trail
static const float HW_SPEED_NEAR = 24.0;     // columns per second
static const float HW_SPEED_FAR = 24.0;
static const float HW_SPEED_TRUCK = 9.0;
static const float HW_POLICE_SPEED = 42.0;
static const float HW_TRUCK_LEN = 30.0;      // a long truck, in columns (a car is 12)
static const float HW_BUS_LEN = 36.0;        // a coach
static const float HW_BUS_CHANCE = 0.03;     // per slot, so roughly one coach every ten minutes

float
hw_base(float U) {
    return HW_BASE_ROWS * U;
}

// How busy a stream is at a given moment: sometimes a few cars here and there, sometimes
// an unbroken line, changing slowly over minutes.
float
hw_density(float t, float phase, float lo) {
    float u = 0.5 + 0.5 * (0.6 * sin(t * 6.2832 / 330.0 + phase) + 0.4 * sin(t * 6.2832 / 137.0 + phase * 2.3));
    return lerp(lo, 1.0, smoothstep(0.25, 0.75, u));
}

// One stream of vehicles on a lane. dir = +1 moves right. kind 0 = car, 1 = truck.
float3
hw_stream(float2 g, float row, float speed, float dir, float phase, float lo, float len, int kind, float cap,
          float t, float rain, float lit) {
    float reach = 6.0 + 3.0 * rain;                    // the reflection on the road stays short
    // Only the nearest lane keeps a long reflection. The lanes behind it get a short one, so that a
    // far car's reflection does not run down through the lane in front of it.
    float rr = row < 12.0 ? reach : 2.0 + 1.0 * rain;
    float dy0 = g.y - row;
    if (dy0 > 14.0 || dy0 < -reach - 8.0) return float3(0.0);   // far enough for the glow to have faded
    float xw = g.x - dir * speed * t;
    float f = floor(xw / HW_SLOT);
    uint hs = hash3(uint(int(f)), uint(int(row)), 3030u);
    // Traffic density is decided when the slot passes x = 0, so it moves along with the cars.
    float t0 = -dir * (f * HW_SLOT + 0.5 * HW_SLOT) / speed;
    float dens = hw_density(t0, phase, lo) * cap * (1.0 - 0.45 * rain);
    if (rnd(hs, 1u) > dens) return float3(0.0);

    // Seen from the side, a vehicle shows one headlamp at the front and one tail lamp at the back.
    float jit = floor(rnd(hs, 6u) * 3.0) - 1.0;        // its own place in the lane
    float dy = dy0 - jit;
    float sz = 0.85 + 0.5 * rnd(hs, 7u);               // light size
    float tl = 6.0 + 8.0 * rnd(hs, 8u);                // tail light streak
    bool fwd = dir > 0.0;
    // Room left round the vehicle in its slot: the glow must have faded away before the slot ends,
    // or it would be cut off in a straight line.
    float lo_x = fwd ? (HW_TRAIL_MAX + 2.0) : HW_GLOW_ROOM;
    float hi_x = fwd ? (HW_SLOT - len - HW_GLOW_ROOM) : (HW_SLOT - len - HW_TRAIL_MAX - 2.0);
    float cx = f * HW_SLOT + lo_x + floor(rnd(hs, 2u) * (hi_x - lo_x));
    float lx = xw - cx;                                // 0 .. len along the vehicle
    float front_x = fwd ? len : 0.0;
    float rear_x = fwd ? 0.0 : len;
    float3 head_c = float3(1.0, 0.90, 0.62);
    float3 tail_c = float3(1.0, 0.10, 0.06);
    float warm = 0.85 + 0.30 * rnd(hs, 3u);
    float3 acc = float3(0.0);

    // The headlamp: a bright core and a wide soft glow, a little lower than the body's middle.
    // In the rain the glow smears sideways, along the road, not down.
    float sx = 1.0 / (1.0 + 0.8 * rain);
    float dh = length(float2((lx - front_x) * sx, dy));
    float core_h = 1.0 - smoothstep(0.8 * sz, 1.6 * sz, dh);
    float glow_h = exp(-dh / (3.2 * sz)) * 0.55 + exp(-dh / (8.0 * sz)) * 0.12;
    // The tail lamp: smaller and redder, with a short streak behind it.
    float dt = length(float2((lx - rear_x) * sx, dy));
    float core_t = 1.0 - smoothstep(0.6 * sz, 1.3 * sz, dt);
    float glow_t = exp(-dt / (2.4 * sz)) * 0.45 + exp(-dt / (6.0 * sz)) * 0.08;
    float k_h = 1.0, k_t = 1.0;
    if (kind == 1) { k_h = 0.8; k_t = 0.8; }
    if (kind == 2) { k_h = 1.1; k_t = 1.1; }
    acc += head_c * (warm * k_h * (core_h + glow_h));
    acc += tail_c * (warm * k_t * (core_t + glow_t));

    float behind = fwd ? (rear_x - lx) : (lx - rear_x);
    float tlen = (kind >= 1 ? 0.6 : 1.0) * tl;
    if (behind > 0.0 && behind < tlen) {
        float line_a = 1.0 - smoothstep(0.3, 1.1, abs(dy));
        acc += tail_c * (0.30 * warm * line_a * pow(1.0 - behind / tlen, 1.6));
    }

    float df = fwd ? (len - lx) : lx;                  // distance back from the front
    float nr = row < 12.0 ? 1.0 : 0.0;                 // the nearest lane: big vehicles are drawn larger and brighter there
    if (kind == 1) {
        // A long truck: amber marker lights along the top edge (a little lower over the cab),
        // and two dim lamps at the rear.
        if (lx >= 0.0 && lx <= len) {
            float m = step(frac(lx / 3.0), lerp(0.34, 0.5, nr));
            float top = (df < 7.0 ? 2.0 : 3.0) + nr;
            if (abs(dy - top) < 0.7) acc += float3(1.0, 0.55, 0.08) * (lerp(0.6, 0.95, nr) * m);
            // A faint line of side lights (two in the nearest lane), so the top row and the headlamp
            // read as one body.
            if ((abs(dy - 1.0) < 0.5 || (nr > 0.5 && abs(dy - 2.0) < 0.5)) && lx > 2.0 && lx < len - 2.0)
                acc += float3(1.0, 0.55, 0.08) * (lerp(0.16, 0.26, nr) * step(frac(lx / 2.0), 0.6));
            float dr = fwd ? lx : (len - lx);
            if (dr < 1.5 && (abs(dy - 1.0) < 0.6 || abs(dy - 3.0) < 0.6)) acc += tail_c * 0.35;
        }
    }
    if (kind == 2) {
        // A coach: one row of lit windows, a warm yellow-green so that they are not taken for the
        // windows of the buildings. Bigger in the nearest lane. A few of them dark.
        float wp = lerp(4.0, 5.0, nr);
        if (lx > 3.0 && lx < len - 3.0 && df > 3.0 && dy > 1.5 && dy < lerp(3.5, 4.5, nr)) {
            float wi = floor(lx / wp);
            float w = step(frac(lx / wp), 0.68);
            float on = step(0.15, rnd(hs, 40u + uint(wi)));
            acc += float3(0.92, 0.95, 0.45) * (lerp(0.5, 0.75, nr) * w * on * (1.0 - 0.3 * rain));
        }
        // A faint line of lights along its lower edge ties the windows to the lamps.
        if (abs(dy - 1.0) < 0.5 && lx > 2.0 && lx < len - 2.0)
            acc += float3(0.9, 0.85, 0.5) * (0.14 * step(frac(lx / 2.0), 0.6));
    }

    // The reflections of both lamps on the road below, a vertical smear.
    if (dy < -1.0) {
        float k = clamp((-dy - 1.0) / rr, 0.0, 1.0);
        float at_h = step(abs(lx - front_x), 0.9 * sz);
        float at_t = step(abs(lx - rear_x), 0.9 * sz);
        acc += (head_c * at_h + tail_c * at_t * 0.8) * ((0.28 + 0.10 * rain) * (1.0 - k) * (1.0 - k));
    }
    return acc * lit;
}

// The whole road, lamps, bokeh and glow: everything the highway adds besides the skyline.
float3
highway(float2 p, float U, float W, float H, uint ts, float fr, float bg, float rain, float act, float2 vp_dummy) {
    float2 g = floor(p / U);
    float t = float(ts % 21600u) + fr;
    float lit = smoothstep(0.0, 0.2, bg);
    float3 acc = float3(0.0);
    float base = HW_BASE_ROWS;

    // The city glow over the horizon, warm and low.
    if (g.y >= base) {
        float h = (g.y - base) / (0.30 * (H / U));
        acc += float3(1.0, 0.55, 0.22) * (0.06 * lit * (1.0 - smoothstep(0.0, 1.0, h)));
    }

    if (g.y < base) {
        // The rail along the road's edge, and the deck's edge below it.
        if (g.y == 5.0 && (int(g.x) & 3) == 0) acc += float3(0.30, 0.22, 0.12) * (0.4 * lit);
        if (g.y == 4.0) acc += float3(0.20, 0.15, 0.10) * (0.18 * lit);
    }

    // Four lanes. From the top: slow trucks and coaches going left, fast cars going left, fast cars going right,
    // and slow cars and now and then a truck going right.
    // Traffic and the police car. This reaches above the road's edge so that the glow of the
    // vehicles is not cut off in a straight line there.
    if (g.y < base + 18.0) {
        acc += hw_stream(g, HW_ROW_TRUCK, HW_SPEED_FAR, -1.0, 1.7, 0.10, 12.0, 0, 1.0, t, rain, lit);
        acc += hw_stream(g, HW_ROW_TRUCK, HW_SPEED_FAR * 1.4, -1.0, 2.9, 0.00, 12.0, 0, 1.0, t, rain, lit);
        acc += hw_stream(g, HW_ROW_FAR, HW_SPEED_TRUCK, -1.0, 4.1, 0.05, HW_TRUCK_LEN, 1, 0.35, t, rain, lit) * 0.9;
        // A coach, not often: slow and long, with its row of lit windows.
        acc += hw_stream(g, HW_ROW_FAR, HW_SPEED_TRUCK * 1.35, -1.0, 8.3, 0.5, HW_BUS_LEN, 2, HW_BUS_CHANCE, t, rain, lit);
        acc += hw_stream(g, HW_ROW_FASTR, HW_SPEED_NEAR * 1.8, 1.0, 5.2, 0.05, 12.0, 0, 1.0, t, rain, lit);
        acc += hw_stream(g, HW_ROW_FASTR, HW_SPEED_NEAR * 1.4, 1.0, 3.7, 0.00, 12.0, 0, 1.0, t, rain, lit);
        acc += hw_stream(g, HW_ROW_NEAR, HW_SPEED_NEAR * 0.5, 1.0, 0.4, 0.12, 12.0, 0, 1.0, t, rain, lit);
        // Now and then a truck in the slow lane going right.
        acc += hw_stream(g, HW_ROW_NEAR, HW_SPEED_TRUCK * 1.4, 1.0, 6.1, 0.00, HW_TRUCK_LEN * 1.2, 1, 0.2, t, rain, lit) * 0.9;
        // And a coach, bigger, in the same lane.
        acc += hw_stream(g, HW_ROW_NEAR, HW_SPEED_TRUCK * 1.2, 1.0, 9.7, 0.5, HW_BUS_LEN * 1.1, 2, HW_BUS_CHANCE, t, rain, lit);

        // The police car: very rarely, fast in the right-hand fast lane, with its flashers.
        // It drives all the way across, whatever the width of the window (the speed is fixed).
        Event e_pol = make_event(ts, fr, 300u, 0.10, (W / U + 40.0) / HW_POLICE_SPEED, 0.0, 6161u);
        if (e_pol.active) {
            // Like everything else on the road it goes with the round: it is not there in the dark
            // opening, and it goes out with the road lights at the end.
            float ev = event_env(e_pol, 1.0) * act * lit;
            // The same length as the other cars (12 cells): the tail lamp at the back, the
            // headlamp at the front, a faint line of light between them, and the light bar on the roof.
            float cx = e_pol.lt * HW_POLICE_SPEED - 20.0;   // the back of the car
            float dxp = g.x - cx;
            float dyp = g.y - (HW_ROW_FASTR + 2.0);
            bool phase_a = frac(e_pol.lt * 4.0) < 0.5;
            float3 ca = phase_a ? float3(1.0, 0.08, 0.05) : float3(0.1, 0.25, 1.0);
            float3 cb = phase_a ? float3(0.1, 0.25, 1.0) : float3(1.0, 0.08, 0.05);
            float da = length(float2(dxp - 4.0, dyp));
            float db = length(float2(dxp - 8.0, dyp));
            acc += ca * ((1.0 - smoothstep(0.6, 6.0, da)) * 1.2) * ev;
            acc += cb * ((1.0 - smoothstep(0.6, 6.0, db)) * 0.8) * ev;
            float dh = length(float2(dxp - 12.0, g.y - HW_ROW_FASTR));
            acc += float3(1.0, 0.92, 0.7) * ((1.0 - smoothstep(0.5, 2.5, dh)) + 0.45 * exp(-dh / 3.0)) * ev;
            float dtp = length(float2(dxp, g.y - HW_ROW_FASTR));
            acc += float3(1.0, 0.10, 0.06) * ((1.0 - smoothstep(0.5, 1.4, dtp)) + 0.40 * exp(-dtp / 2.4)) * ev;
            if (dxp > 1.5 && dxp < 10.5 && abs(g.y - (HW_ROW_FASTR + 1.0)) < 0.5)
                acc += float3(0.9, 0.9, 1.0) * (0.14 * step(frac(dxp / 2.0), 0.6)) * ev;
        }
    }

    // Street lamps along the road, evenly spaced, a few of them dead.
    float k = floor((g.x + 0.5 * HW_LAMP_SPACING) / HW_LAMP_SPACING);
    float lxr = g.x - k * HW_LAMP_SPACING;
    uint hk = hash2(uint(int(k)), 8181u);
    if (rnd(hk, 1u) > 0.06) {
        float lamp_on = lit;
        float dxl = lxr;
        if (abs(dxl) < 0.6 && g.y >= 6.0 && g.y < HW_LAMP_ROWS) acc += float3(0.10, 0.09, 0.07) * lamp_on;
        float2 head_pos = float2(0.0, HW_LAMP_ROWS);
        float d = length(float2(dxl, g.y - head_pos.y));
        acc += float3(1.0, 0.55, 0.16) * lamp_on * ((1.0 - smoothstep(1.0, 2.4, d)) * 0.9 + 0.38 * exp(-d * d / 21.0) + 0.14 * exp(-d * d / 150.0));
        // A pool of light on the road under it, and on the wet road a long streak.
        float2 pool = float2(dxl, (g.y - 12.0) * 2.2);
        if (g.y < base) acc += float3(1.0, 0.5, 0.15) * (lamp_on * 0.07 * exp(-dot(pool, pool) / 260.0));
        if (rain > 0.0 && g.y < 22.0 && g.y > 5.0 && abs(dxl) < 1.2)
            acc += float3(1.0, 0.55, 0.16) * (lamp_on * rain * 0.35 * (1.0 - (22.0 - g.y) / 17.0));
    }

    // In the rain, the lights of the city and the lamps blur into big soft discs.
    if (rain > 0.0 && g.y >= base) {
        float cw = 36.0, ch = 28.0;
        float cxi = floor(g.x / cw);
        float cyi = floor((g.y - base) / ch);
        if (cyi >= 0.0 && cyi < 4.0) {
            uint hb = hash3(uint(int(cxi)), uint(int(cyi)), 4141u);
            if (rnd(hb, 1u) < 0.5) {
                float2 c = float2(cxi * cw + 7.0 + rnd(hb, 2u) * 22.0, base + cyi * ch + 7.0 + rnd(hb, 3u) * 14.0);
                float rr = 4.0 + 2.5 * rnd(hb, 4u);
                float d = length(float2(g.x, g.y) - c);
                float tw = 0.7 + 0.3 * sin(t * 0.5 + rnd(hb, 5u) * 6.283);
                float3 col = float3(1.0, 0.70, 0.35);
                float ch5 = rnd(hb, 6u);
                if (ch5 > 0.80) col = float3(1.0, 0.25, 0.18);
                else if (ch5 > 0.60) col = float3(0.55, 0.75, 1.0);
                else if (ch5 > 0.40) col = float3(1.0, 0.95, 0.80);
                float disc = (1.0 - smoothstep(rr * 0.7, rr, d)) * 0.8 + exp(-pow((d - rr * 0.85) / 0.9, 2.0)) * 0.35;
                acc += col * (disc * 0.16 * tw * rain * lit);
            }
        }
    }
    return acc;
}

// ---------------------------------------------------------------------------
// Scene 1: the countryside. Two layers of low hills, a few farmhouse windows,
// a lamp, a far road, and now and then a little train. Sizes are in scene pixels.
// ---------------------------------------------------------------------------

static const float CS_FAR_BASE = 0.22;       // heights of the hills, as a share of the window
static const float CS_FAR_AMP = 0.14;
static const float CS_NEAR_BASE = 0.08;
static const float CS_NEAR_AMP = 0.11;
static const float CS_TRAIN_ROW = 0.055;     // the track, in front of the hills, behind the paddies
static const float CS_PADDY_TOP = 0.043;     // the paddies fill the bottom of the window up to here
static const float CS_TRAIN_CAR = 17.0;      // one car, with the gap, in columns
static const float CS_TRAIN_SECONDS = 60.0;  // how long a train takes to cross the window

// The top of a hill layer at column gx, in rows. layer 0 is the far one.
float
cs_ridge(float gx, int layer, uint seed, float Hc) {
    float b = layer == 0 ? CS_FAR_BASE : CS_NEAR_BASE;
    float a = layer == 0 ? CS_FAR_AMP : CS_NEAR_AMP;
    float l1 = layer == 0 ? 120.0 : 85.0;
    float l2 = layer == 0 ? 47.0 : 31.0;
    uint s = seed + uint(layer) * 131u;
    float n = 0.65 * vnoise(gx / l1, s) + 0.35 * vnoise(gx / l2, s + 7u);
    return floor((b + a * n) * Hc);
}

// Big stars: a few stars that are much larger and brighter than the rest, with little
// rays, twinkling slowly. Far from the city lights the sky is full of them.
float3
big_stars(float2 p, float U, uint ts, float fr, float vis) {
    float CELL = 26.0;
    float2 g = floor(p / U);
    float2 cell = floor(g / CELL);
    uint hc = hash3(uint(int(cell.x) + 1024), uint(int(cell.y) + 1024), 8820u);
    if (rnd(hc, 0u) > 0.34 * lerp(1.0, RIOT_BIG, g_riot)) return float3(0.0);
    float2 pos = cell * CELL + float2(4.0 + floor(rnd(hc, 1u) * 18.0), 4.0 + floor(rnd(hc, 2u) * 18.0));
    float2 d = g - pos;
    float r1 = abs(d.x) + abs(d.y);
    if (r1 > 3.0) return float3(0.0);
    float t = float(ts % 600u) + fr;
    float tw = 0.65 + 0.35 * sin(t * (0.6 + 1.6 * rnd(hc, 3u)) + 6.2832 * rnd(hc, 4u));
    bool large = rnd(hc, 5u) > 0.55;
    float a = 0.0;
    if (r1 == 0.0) a = 1.0;
    else if (r1 == 1.0) a = 0.55;
    else if (large && r1 == 2.0 && (d.x == 0.0 || d.y == 0.0)) a = 0.35;
    else if (large && r1 == 3.0 && (d.x == 0.0 || d.y == 0.0)) a = 0.15;
    float3 tint = lerp(float3(0.85, 0.92, 1.0), float3(1.0, 0.90, 0.70), step(0.7, rnd(hc, 6u)));
    float join = saturate((vis - rnd(hc, 7u) * 0.9) * 8.0);
    return tint * (a * tw * (large ? 1.0 : 0.75) * join * (1.0 + 0.5 * g_riot));
}

// Everything the countryside adds besides stars and the sky. covered is set where a hill is
// in front of the sky.
float3
countryside(float2 p, float U, float W, float H, uint ts, float fr, float bg, float sg, float act,
            uint round_n, float moon_x, float moon_str, out bool covered, out float sky_h) {
    float2 g = floor(p / U);
    float Hc = H / U;
    float Wc = W / U;
    uint seed = 9100u + round_n % 61u;
    float tm = float(ts % 21600u) + fr;
    float far_y = cs_ridge(g.x, 0, seed, Hc);
    float near_y = cs_ridge(g.x, 1, seed, Hc);
    float lit = smoothstep(0.0, 0.2, bg);
    float3 haze = float3(0.55, 0.65, 1.0);
    float3 acc = float3(0.0);
    covered = false;
    sky_h = g.y - far_y;                               // rows above the far hills

    // The hills are dark; the sky behind them glows a little near the horizon, which is
    // what shows their outline. The far hills are a touch lighter than the near ones.
    if (g.y < near_y) {
        covered = true;
        // The paddies in front: still water that holds a faint copy of the sky and its stars.
        if (g.y < floor(CS_PADDY_TOP * Hc)) {
            float fxp = floor(g.x / 52.0);
            float lxp = g.x - fxp * 52.0;
            float byp = floor(g.y / 9.0);
            float lyp = g.y - byp * 9.0;
            uint hp = hash3(uint(int(fxp)), uint(int(byp)), seed + 91u);
            if (lxp >= 2.0 && lyp >= 1.0 && rnd(hp, 0u) > 0.15) {
                acc += float3(0.45, 0.55, 0.90) * (0.022 * sg);
                float gyl = step(0.988, rnd(hash3(uint(int(g.x)), uint(int(g.y)), 8810u + ts / 2u)));
                acc += float3(0.85, 0.90, 1.0) * (gyl * 0.55 * sg);
                // The moon's path on the water: a faint broken streak below the moon, wider
                // towards us, kept dim so it does not drown the fireflies.
                float padtop = floor(CS_PADDY_TOP * Hc);
                float shim = vnoise(g.y * 0.7 + tm * 0.8, 8830u);
                float hwm = 3.0 + (padtop - g.y) * 0.45;
                float path = 1.0 - smoothstep(0.0, hwm, abs(g.x - moon_x) + (shim - 0.5) * 6.0);
                float dash = smoothstep(0.35, 0.75, vnoise(g.x * 0.35 + tm * 0.5 + g.y * 3.1, 8832u));
                acc += float3(1.0, 0.90, 0.62) * (moon_str * path * dash * 0.45);
            }
        }
    } else if (g.y < far_y) {
        covered = true;
        acc += haze * (0.018 * sg);
    } else {
        float h = (g.y - far_y) / (0.30 * Hc);
        acc += haze * (0.05 * sg * (1.0 - smoothstep(0.0, 1.0, h)));
    }

    // Farmhouse windows on the near hill: a pair of small warm lights here and there.
    float s = floor(g.x / 45.0);
    uint hw = hash2(uint(int(s)), seed + 17u);
    if (rnd(hw, 1u) < 0.65) {
        float wx = s * 45.0 + 8.0 + floor(rnd(hw, 2u) * 28.0);
        float dxw = g.x - wx;
        if (dxw > -6.0 && dxw < 10.0) {
            float wy = cs_ridge(wx, 1, seed, Hc) - 6.0;
            float on = step(0.3, rnd(hash3(uint(int(s)), ts / 120u, 3u), 0u));
            // Late in the night the farmhouses go dark, one by one.
            float out_h = lerp(0.50, 0.90, rnd(hw, 4u));
            on *= 1.0 - (rnd(hw, 5u) < 0.8 ? smoothstep(out_h, out_h + 0.01, g_round_ph) : 0.0);
            float2 d = float2(dxw, g.y - wy);
            float3 wc = float3(1.0, 0.72, 0.35);
            if (d.y >= 0.0 && d.y < 2.0 && ((d.x >= 0.0 && d.x < 2.0) || (d.x >= 4.0 && d.x < 6.0 && rnd(hw, 3u) < 0.6)))
                acc += wc * (0.9 * on * lit);
            acc += wc * (0.10 * on * lit * exp(-dot(d - float2(1.0, 0.5), d - float2(1.0, 0.5)) / 18.0));
        }
    }

    // A few lights on the far hill too, smaller and dimmer.
    {
        float sf = floor(g.x / 60.0);
        uint hf = hash2(uint(int(sf)), seed + 29u);
        if (rnd(hf, 1u) < 0.4) {
            float fx0 = sf * 60.0 + 6.0 + floor(rnd(hf, 2u) * 45.0);
            float fy0 = cs_ridge(fx0, 0, seed, Hc) - 5.0;
            float onf = step(0.3, rnd(hash3(uint(int(sf)), ts / 150u, 4u), 0u));
            float out_f = lerp(0.50, 0.90, rnd(hf, 4u));
            onf *= 1.0 - smoothstep(out_f, out_f + 0.01, g_round_ph);
            if (g.x == fx0 && g.y == fy0) acc += float3(1.0, 0.72, 0.35) * (0.55 * onf * lit);
        }
    }

    // One street lamp on the hill.
    float lamp_x = floor((0.2 + 0.6 * rnd(hash2(round_n, 5151u))) * Wc);
    {
        float base_y = cs_ridge(lamp_x, 1, seed, Hc);
        float2 d = float2(g.x - lamp_x, g.y - (base_y + 13.0));
        if (abs(d.x) < 0.6 && g.y >= base_y && g.y < base_y + 13.0) acc += float3(0.10, 0.09, 0.07) * lit;
        float r2 = dot(d, d);
        acc += float3(1.0, 0.60, 0.20) * (lit * ((1.0 - smoothstep(1.0, 2.2, sqrt(r2))) * 0.9 + 0.38 * exp(-r2 / 21.0) + 0.12 * exp(-r2 / 150.0)));
    }

    // A car far away on a road over the far hill: two tiny lights crossing slowly.
    Event ec = make_event(ts, fr, 120u, 0.4, 70.0, 0.0, 6363u);
    if (ec.active) {
        bool right = rnd(ec.h, 1u) > 0.5;
        float xp = floor(ec.lt / 70.0 * (Wc + 16.0) - 8.0);
        if (!right) xp = Wc - 1.0 - xp;
        // A country road is not smooth: now and then the car jolts up a row.
        float jolt = step(1.3, sin(ec.lt * 9.0) + sin(ec.lt * 5.3));
        float yp = cs_ridge(xp, 0, seed, Hc) - 1.0 + jolt;
        float hx = right ? 3.0 : -3.0;
        float2 dh = g - float2(xp + hx, yp);
        float2 dt = g - float2(xp, yp);
        acc += float3(1.0, 0.95, 0.80) * (0.8 * act * (step(dot(dh, dh), 0.5) + 0.2 * exp(-dot(dh, dh) / 3.0)));
        acc += float3(1.0, 0.15, 0.10) * (0.6 * act * (step(dot(dt, dt), 0.5) + 0.2 * exp(-dot(dt, dt) / 3.0)));
    }

    // The train, about every ten minutes: lit windows, a headlight, and the crossing flashers
    // blinking while it passes. It runs along the foot of the hills, behind the paddies.
    Event et = make_event(ts, fr, 600u, 0.9, CS_TRAIN_SECONDS, 0.0, 7272u);
    if (et.active) {
        float ty = floor(CS_TRAIN_ROW * Hc);
        float n = 1.0 + floor(rnd(et.h, 1u) * 5.0);
        float len = n * CS_TRAIN_CAR;
        bool right = rnd(et.h, 2u) > 0.5;
        float xx = right ? g.x : Wc - 1.0 - g.x;
        float head = -20.0 + (et.lt / CS_TRAIN_SECONDS) * (Wc + 40.0 + len);
        float tg = lit * act;
        float rel = head - xx;
        float dy = g.y - ty;
        {
            if (rel >= 0.0 && rel < len && dy >= 0.0 && dy < 4.0) {
                float ci = floor(rel / CS_TRAIN_CAR);
                float lc = rel - ci * CS_TRAIN_CAR;
                if (lc < 16.0) {
                    if (dy == 0.0 || dy == 3.0) {
                        acc += float3(0.30, 0.32, 0.40) * (0.20 * tg);
                    } else if (lc >= 1.0 && lc < 15.0 && fmod(lc - 1.0, 5.0) < 3.0) {
                        float dark = step(0.12, rnd(hash3(uint(int(ci)), uint(int((lc - 1.0) / 5.0)), et.h), 0u));
                        acc += float3(1.0, 0.93, 0.72) * (0.8 * dark * tg);
                    } else {
                        acc += float3(0.30, 0.32, 0.40) * (0.10 * tg);
                    }
                }
            }
            // The headlight and its glow.
            float2 dl = float2(xx - head - 1.0, dy - 1.5);
            acc += float3(1.0, 0.95, 0.80) * (tg * (step(dot(dl, dl), 1.2) * 0.9 + 0.45 * exp(-dot(dl, dl) / 12.0)));
        }
        // The crossing: two red lamps on a pole that blink one after the other while the
        // train is near.
        float xc = floor((0.2 + 0.6 * rnd(et.h, 3u)) * Wc);
        float xcx = right ? xc : Wc - 1.0 - xc;
        if (head > xcx - 70.0 && head - len < xcx + 8.0) {
            float ph = step(0.5, frac(tm * 1.5));
            float2 dp = g - float2(xc, ty);
            if (abs(dp.x) < 0.6 && dp.y >= 0.0 && dp.y < 9.0) acc += float3(0.10, 0.09, 0.08) * lit;
            float2 l1 = g - float2(xc - 2.0, ty + 9.0);
            float2 l2 = g - float2(xc + 2.0, ty + 9.0);
            float r1 = dot(l1, l1);
            float r2 = dot(l2, l2);
            acc += float3(1.0, 0.08, 0.05) * (lit * (ph * (step(r1, 1.2) * 0.9 + 0.5 * exp(-r1 / 6.0)) + (1.0 - ph) * (step(r2, 1.2) * 0.9 + 0.5 * exp(-r2 / 6.0))));
        }
    }
    return acc;
}

// Fireflies that glow: big soft green lights drifting just above the ground, blinking.
float3
fireflies_glow(float2 p, float U, float H, uint ts, float fr, float vis) {
    float CELL = 34.0;
    float2 g = floor(p / U);
    float2 cell = floor(g / CELL);
    if ((cell.y + 1.0) * CELL * U > FIREFLY_Y_MAX * H) return float3(0.0);
    uint hc = hash3(uint(int(cell.x) + 1024), uint(int(cell.y) + 1024), 8800u);
    if (rnd(hc, 0u) > FIREFLY_DENSITY) return float3(0.0);

    float t = float(ts % 600u) + fr;
    float w = 0.0104720;
    float k1 = 20.0 + floor(20.0 * rnd(hc, 1u));
    float k2 = 20.0 + floor(20.0 * rnd(hc, 2u));
    float2 base = float2(12.0 + 10.0 * rnd(hc, 3u), 12.0 + 10.0 * rnd(hc, 4u));
    float2 pos = cell * CELL + base
               + float2(sin(t * w * k1 + 6.2832 * rnd(hc, 5u)) * 10.0,
                        sin(t * w * k2 + 6.2832 * rnd(hc, 6u)) * 6.0);
    float2 d = g - floor(pos);
    float bk = 70.0 + floor(70.0 * rnd(hc, 7u));       // a slow blink, every 4 to 9 s
    float on = smoothstep(0.0, 0.95, sin(t * w * bk + 6.2832 * rnd(hc, 8u)));
    float r2 = dot(d, d);
    float a = (1.0 - smoothstep(0.8, 1.8, sqrt(r2))) + 0.45 * exp(-r2 / 7.0) + 0.10 * exp(-r2 / 40.0);
    return FIREFLY_COLOR * (a * on * vis);
}

// ---------------------------------------------------------------------------
// Scene 3: the mountains. Jagged ridges against a faint glow, and a camp on a flat
// meadow: tents lit from inside, a fire with rising sparks, and one to five people
// sitting round it. A stream runs along the bottom. Sizes are in scene pixels.
// ---------------------------------------------------------------------------

static const float MT_FAR_BASE = 0.16;       // heights of the ridges, as a share of the window
static const float MT_FAR_AMP = 0.28;
static const float MT_NEAR_BASE = 0.07;
static const float MT_NEAR_AMP = 0.14;
static const float MT_CAMP_ROW = 0.075;      // the meadow where the camp stands
static const float MT_STREAM_ROW = 0.03;     // the stream, near the bottom

// The top of a ridge at column gx, in rows. layer 0 is the far one. Ridged noise gives
// sharp peaks; the near ridge is flattened round the camp.
float
mt_ridge(float gx, int layer, uint seed, float Hc, float camp_x) {
    float b = layer == 0 ? MT_FAR_BASE : MT_NEAR_BASE;
    float a = layer == 0 ? MT_FAR_AMP : MT_NEAR_AMP;
    float l1 = layer == 0 ? 95.0 : 70.0;
    float l2 = layer == 0 ? 28.0 : 22.0;
    uint s = seed + uint(layer) * 131u;
    float r1 = 1.0 - abs(2.0 * vnoise(gx / l1, s) - 1.0);
    float r2 = 1.0 - abs(2.0 * vnoise(gx / l2, s + 7u) - 1.0);
    float h = floor((b + a * (0.7 * r1 + 0.3 * r2)) * Hc);
    if (layer == 1) h = lerp(h, floor(MT_CAMP_ROW * Hc), 1.0 - smoothstep(62.0, 95.0, abs(gx - camp_x)));
    return h;
}

// How many people sit round the fire this round: one to five.
float
mt_people(uint round_n) {
    float r = rnd(hash2(round_n, 6161u));
    return r < 0.35 ? 1.0 : (r < 0.65 ? 2.0 : (r < 0.85 ? 3.0 : (r < 0.95 ? 4.0 : 5.0)));
}

// A seated person as 7 by 5 cells, facing right. bit 6 is the leftmost column.
bool
mt_person_bit(int row, int col) {
    uint m = row == 0 || row == 1 ? 0x18u : (row == 2 ? 0x38u : (row == 3 ? 0x3Eu : 0x3Fu));
    return col >= 0 && col < 7 && ((m >> uint(6 - col)) & 1u) != 0u;
}

// A standing person as 5 by 10 cells, seen against the dawn, which is on the left. Three
// poses: standing, stretching with both arms up, one hand raised to the light. bit 4 is the leftmost column.
static const uint MT_STAND[30] = {
    0x0Eu, 0x0Eu, 0x1Fu, 0x1Fu, 0x0Eu, 0x0Eu, 0x0Eu, 0x0Au, 0x0Au, 0x0Au,
    0x11u, 0x15u, 0x0Eu, 0x1Fu, 0x0Eu, 0x0Eu, 0x0Eu, 0x0Au, 0x0Au, 0x0Au,
    0x10u, 0x1Eu, 0x1Eu, 0x1Fu, 0x0Eu, 0x0Eu, 0x0Eu, 0x0Au, 0x0Au, 0x0Au };

bool
mt_stand_bit(int pose, int row, int col) {
    return col >= 0 && col < 5 && row >= 0 && row < 10 && ((MT_STAND[pose * 10 + row] >> uint(4 - col)) & 1u) != 0u;
}

float3
mountain(float2 p, float U, float W, float H, uint ts, float fr, float cg, float sg, float act,
         uint round_n, float moon_x, float moon_str, float rain, out bool covered, out float sky_h) {
    float2 g = floor(p / U);
    float Hc = H / U;
    float Wc = W / U;
    uint seed = 9300u + round_n % 53u;
    float tm = float(ts % 21600u) + fr;
    float camp_x = floor((0.3 + 0.4 * rnd(hash2(round_n, 6262u))) * Wc);
    float camp_y = floor(MT_CAMP_ROW * Hc);
    float far_y = mt_ridge(g.x, 0, seed, Hc, camp_x);
    float near_y = mt_ridge(g.x, 1, seed, Hc, camp_x);
    float3 haze = float3(0.50, 0.62, 1.0);
    float3 acc = float3(0.0);
    covered = false;
    sky_h = g.y - far_y;

    // Ridges are dark; the sky behind them glows a little, which shows their outline.
    if (g.y < near_y) {
        covered = true;
        // The stream: a thin ribbon of still water that holds the sky, the stars and the moon.
        float sy = floor(MT_STREAM_ROW * Hc + 3.0 * sin(g.x / 31.0 + float(seed % 7u)));
        if (abs(g.y - sy) < 1.6) {
            acc += float3(0.45, 0.55, 0.90) * (0.03 * sg);
            float gyl = step(0.985, rnd(hash3(uint(int(g.x)), uint(int(g.y)), 8910u + ts / 2u)));
            acc += float3(0.85, 0.90, 1.0) * (gyl * 0.55 * sg);
            float shim = vnoise(g.y * 0.9 + tm * 0.8, 8930u);
            float path = 1.0 - smoothstep(0.0, 5.0, abs(g.x - moon_x) + (shim - 0.5) * 6.0);
            float dash = smoothstep(0.35, 0.75, vnoise(g.x * 0.35 + tm * 0.5, 8932u));
            acc += float3(1.0, 0.90, 0.62) * (moon_str * path * dash * 0.45);
        }
    } else if (g.y < far_y) {
        covered = true;
        acc += haze * (0.018 * sg);
        // The moon catches the peaks on the side that faces it.
        if (g.y >= far_y - 2.0) {
            float sl = mt_ridge(g.x + 1.0, 0, seed, Hc, camp_x) - mt_ridge(g.x - 1.0, 0, seed, Hc, camp_x);
            float toward = (moon_x > g.x) ? -sl : sl;
            float face = toward > 0.0 ? 1.0 : 0.3;
            float fall = 1.0 - smoothstep(0.15, 0.8, abs(moon_x - g.x) / Wc);
            acc += float3(0.80, 0.85, 1.0) * (0.22 * moon_str * face * fall * (g.y >= far_y - 1.0 ? 1.0 : 0.5));
        }
    } else {
        float h = (g.y - far_y) / (0.30 * Hc);
        acc += haze * (0.05 * sg * (1.0 - smoothstep(0.0, 1.0, h)));
    }

    // The camp.
    float dxc = g.x - camp_x;
    // The box is wide enough for every glow to have faded before its edge, or the edge would show.
    if (abs(dxc) < 150.0 && g.y < camp_y + 70.0) {
        float n = mt_people(round_n);
        float flick = 0.75 + 0.25 * vnoise(tm * 11.0, 8901u) + 0.10 * vnoise(tm * 27.0, 8902u);
        // Late in the night the fire is left to die down to embers, and nobody feeds it again.
        float fl = 1.0 - smoothstep(0.64, 0.86, g_round_ph);
        float fs = 0.2 + 0.8 * fl;
        // Now and then a log goes on and the fire flares up.
        Event ef = make_event(ts, fr, 75u, 0.5, 8.0, 0.0, 7373u);
        float flare = ef.active ? smoothstep(0.0, 0.4, ef.lt) * (1.0 - smoothstep(1.0, 6.0, ef.lt)) * fl : 0.0;
        // Everybody turns in, one by one, before the moon is down, and comes out again at dawn.
        int nt = 1 + (n >= 3.0 ? 1 : 0) + (n >= 5.0 ? 1 : 0);
        float sleep_at[5];
        float up_at[5];
        for (int j = 0; j < 5; j++) {
            sleep_at[j] = lerp(0.60, 0.80, rnd(hash2(round_n, 6500u + uint(j))));
            up_at[j] = FADE_START + lerp(0.05, 0.30, rnd(hash2(round_n, 6600u + uint(j)))) * (1.0 - FADE_START);
        }
        // In the rain everybody is in the tent: the fire goes out and the people are gone,
        // and only the tents stay lit. It fades over the first seconds of rain.
        float clit = smoothstep(0.0, 0.2, cg);
        float fi = (1.0 - smoothstep(0.0, 0.6, saturate(rain))) * clit;

        // Tents, lit from inside by a lantern: more of them when there are more people.
        float tents[3] = { -30.0, 34.0, -54.0 };
        for (int k = 0; k < 3; k++) {
            if (k == 1 && n < 3.0) continue;
            if (k == 2 && n < 5.0) continue;
            float tx = camp_x + tents[k];
            float dx = g.x - tx;
            float h = g.y - camp_y;
            if (abs(dx) < 26.0 && h > -16.0 && h < 24.0) {
                // Its lantern is turned down to a spark when its sleepers lie down, and stays so.
                float turned = 0.0;
                float cnt = 0.0;
                for (int j = 0; j < 5; j++) {
                    if (float(j) >= n || (j % nt) != k) continue;
                    turned += smoothstep(sleep_at[j], sleep_at[j] + 0.012, g_round_ph);
                    cnt += 1.0;
                }
                float lamp = 1.0 - 0.90 * (cnt > 0.0 ? turned / cnt : 0.0);
                float tint = 0.85 + 0.3 * rnd(hash2(round_n, 6300u + uint(k)));
                float3 tc = float3(1.0, 0.62, 0.25) * tint;
                if (h >= 0.0 && h < 9.0) {
                    float hw = floor(7.0 * (1.0 - h / 9.0));
                    if (abs(dx) <= hw) {
                        float body = 0.26;
                        if (abs(dx) < 0.6 && h < 5.0) body = 0.62;       // the door
                        if (abs(dx) >= hw - 0.5) body = 0.10;            // the edge of the cloth
                        acc += tc * (body * clit * lamp);
                    }
                }
                acc += tc * (0.09 * clit * lamp * exp(-(dx * dx + (h - 4.0) * (h - 4.0)) / 110.0));
            }
        }

        // The fire: logs, flames, a warm glow on everything near it.
        float dyl = g.y - camp_y;
        if (dyl >= 0.0 && dyl < 2.0 && abs(dxc) <= 3.0) acc += float3(0.35, 0.14, 0.04) * (0.9 * fi * (0.25 + 0.75 * fl) * (0.6 + 0.4 * flick));
        float fh = (3.0 + 2.5 * vnoise(tm * 8.0, 8903u)) * smoothstep(0.05, 0.6, fl) + 3.5 * flare;
        float dyf = g.y - camp_y - 1.0;
        if (dyf >= 0.0 && dyf < fh && fh > 1.0) {
            float tt = dyf / fh;
            float sway = sin(tm * 9.0 + dyf) * 0.8 * tt;
            if (abs(dxc - sway) <= 2.5 * (1.0 - tt) + 0.5)
                acc += lerp(float3(1.0, 0.85, 0.35), float3(1.0, 0.25, 0.05), tt) * (0.95 * fi * flick);
        }
        float r2 = dxc * dxc + (g.y - camp_y - 2.0) * (g.y - camp_y - 2.0);
        acc += float3(1.0, 0.50, 0.15) * (fi * fs * flick * (1.0 + 0.8 * flare) * (0.30 * exp(-r2 / 338.0) + 0.035 * exp(-r2 / 1100.0)));

        // Sparks that rise, drift and die out; a burst when the fire flares.
        if (abs(dxc) < 16.0 && g.y > camp_y && g.y < camp_y + 28.0) {
            int nsp = int((6.0 + 8.0 * flare) * smoothstep(0.2, 0.7, fl));
            for (int k = 0; k < 14; k++) {
                if (k >= nsp) break;
                uint hk = hash2(uint(k), 6400u);
                float period = 1.6 + 1.6 * rnd(hk, 1u);
                float u = frac(tm / period + rnd(hk, 2u));
                float xo = (rnd(hk, 3u) - 0.5) * 8.0 * u + sin(tm * 3.0 + float(k)) * 1.5 * u;
                float yo = 2.0 + u * 24.0;
                if (abs(g.x - (camp_x + floor(xo))) < 0.5 && abs(g.y - (camp_y + floor(yo))) < 0.5)
                    acc += float3(1.0, 0.70, 0.20) * (pow(1.0 - u, 1.2) * fi);
            }
        }

        // The people, sitting on the ground and facing the fire, lit by it. At dawn they come out,
        // sit up for a moment, then stand and watch the sky, each now and then changing how they stand.
        float offs[5] = { -9.0, 9.0, -16.0, 16.0, 23.0 };
        float dg = saturate((g_round_ph - FADE_START) / (1.0 - FADE_START));
        float rim = 0.10 * smoothstep(0.0, 0.3, dg);
        for (int k = 0; k < 5; k++) {
            if (float(k) >= n) break;
            float o = offs[k];
            bool left = o < 0.0;
            float awake = smoothstep(up_at[k], up_at[k] + 0.012, g_round_ph);
            float before = 1.0 - smoothstep(sleep_at[k], sleep_at[k] + 0.012, g_round_ph);
            float up = smoothstep(up_at[k] + 0.014, up_at[k] + 0.018, g_round_ph);
            float seated = max(before, awake * (1.0 - up));
            if (seated > 0.0) {
                float lx = g.x - (camp_x + o - 3.0);
                int col = left ? int(floor(lx)) : 6 - int(floor(lx));
                int row = int(floor(camp_y + 4.0 - g.y));
                if (lx >= 0.0 && lx < 7.0 && row >= 0 && row < 5 && mt_person_bit(row, col))
                    acc += float3(1.0, 0.55, 0.25) * ((row < 2 ? 0.32 : 0.24) * fi * seated * (0.35 + 0.65 * fl) * (0.6 + 0.4 * flick));
            }
            if (awake * up > 0.0) {
                float lx = g.x - (camp_x + o - 2.0);
                int row = int(floor(camp_y + 9.0 - g.y));
                uint hp = hash3(uint(k), uint(floor(tm / 10.0 + 3.7 * float(k))), round_n);
                float r = rnd(hp, 0u);
                int pose = r < 0.55 ? 0 : (r < 0.80 ? 1 : 2);
                if (lx >= 0.0 && lx < 5.0 && mt_stand_bit(pose, row, int(floor(lx))))
                    acc += (float3(1.0, 0.55, 0.25) * (0.10 * fs * flick) + float3(1.0, 0.62, 0.40) * rim) * (fi * awake * up * (row < 2 ? 1.3 : 1.0));
            }
        }
    }
    return acc;
}

// ---------------------------------------------------------------------------
// The whole scene
// ---------------------------------------------------------------------------

// All the light this shader adds to the background at pixel p.
float3
scene(float2 p, float2 vp, uint ts, float fr,
      float cmd_running, float cmd_age, float4 mouse_pos, float mouse_held, float t10) {
    float U = PIXEL_SCALE > 0.0 ? PIXEL_SCALE : max(2.0, floor(vp.y / 400.0));
    float tsec = float(ts) + fr;

    // How far the build-up has got: 0 = empty, 1 = complete. Above 1 = steady.
    float sgrowth = 2.0;
    float bgrowth = 2.0;
    float camp_growth = 2.0;   // like bgrowth, but the camp stays a little longer into the dawn
    float beacon_on = 1.0;
    float low_first = 1.0;     // 1 while the skyline builds up (low windows first), 0 once it starts to go out
    float act_gate = 1.0;      // 1 while things may happen in the sky, 0 in the dark opening and at the end
    float moon_rise = 1.0;
    float moon_set = 0.0;
    float click_vis = 1.0;  // how visible the click star is: it goes with the round
    float round_ph = 0.35;
    uint round_n = ts / 1800u;
    if (BUILDUP_PERIOD > 0u) {
        float period = float(round_len());
        float ph = (float(ts % round_len()) + fr) / period;
        // The round opens in the dark, then the big meteor, and only then do the stars begin.
        float sc = opening_scale(period);
        float ph_s = (OPENING_DELAY + OPENING_METEOR_DUR) * sc / period;
        float rise_s = smoothstep(ph_s, ph_s + STARS_DONE, ph);
        float rise_b = smoothstep(ph_s + WINDOWS_START, ph_s + WINDOWS_DONE, ph);
        // Good night: at the end of a round the windows go out one by one, each at
        // its own moment, then the red light, and the stars stay the longest.
        float f = saturate((ph - FADE_START) / max(1.0 - FADE_START, 0.0001));
        sgrowth = rise_s * (1.0 - smoothstep(0.30, 1.0, f));
        // Everything that comes and goes in the sky leaves first, before the stars start to go out,
        // and the moon sets behind the skyline.
        act_gate = smoothstep(0.3, 0.8, rise_s) * (1.0 - smoothstep(0.0, 0.15, f));
        moon_rise = smoothstep(ph_s + MOON_RISE_START, ph_s + MOON_RISE_END, ph);
        moon_set = smoothstep(MOON_SET_START, FADE_START, ph);
        bgrowth = rise_b * (1.0 - smoothstep(0.0, 0.65, f));
        camp_growth = rise_b * (1.0 - smoothstep(0.35, 0.95, f));
        low_first = 1.0 - smoothstep(0.0, 0.02, f);
        beacon_on = smoothstep(0.75, 1.0, rise_b) * (1.0 - smoothstep(0.55, 0.80, f));
        // The click star is gone while the sky is dark between rounds, and goes out with the stars.
        click_vis = (1.0 - smoothstep(0.30, 1.0, f)) * smoothstep(ph_s * period, ph_s * period + 2.0, ph * period);
        round_ph = ph;
        g_round_ph = ph;
        g_round_n = ts / round_len();
        round_n = ts / round_len();
    }

    // Which scene this round is set in: a fixed one, or the next in the order.
    g_scene = SCENE < 0 ? SCENE_ORDER[int(round_n % 5u)] : SCENE;

    // A round with no moon: it never rises, so the halo, the washed-out stars and the moonlight
    // on the water and on the whale all go with it. The dawn is untouched.
    bool moonless = MOON_FORCE == 0
        || (MOON_FORCE < 0 && SEASON != 1 && SEASON != 3 && SEASON != 5 && SEASON != 7
            && rnd(hash2(round_n, 7300u)) < MOONLESS_CHANCE);
    if (moonless) moon_rise = 0.0;
    // Without the moon the stars of the countryside, the sea and the mountains riot, and calm down
    // again as the dawn comes.
    g_riot_on = (moonless && (g_scene == 1 || g_scene == 2 || g_scene == 3)) ? 1.0 : 0.0;
    g_riot = g_riot_on * (1.0 - smoothstep(0.76, FADE_START + 0.03, g_round_ph));

    float cyc_ph = (BUILDUP_PERIOD > 0u) ? round_ph : (float(ts % 300u) + fr) / 300.0;

    float3 fx = float3(0.0);
    g_moon_fx = float3(0.0);
    g_bld_fx = float3(0.0);
    g_sil = 0.0;

    // Rain falls in front of everything, the skyline included.
    Event e_rain = make_event(ts, fr, RAIN_SLOT, RAIN_CHANCE, 90.0, 110.0, 5150u);
    float rain_env = (SHOW_RAIN && e_rain.active) ? event_env(e_rain, 10.0) * act_gate : 0.0;
    if (rain_env > 0.0) fx += rain(p, U, vp.y, e_rain.lt, rain_env);

    // The moon: where it is, how much it washes out the stars near it, and how
    // much the rain dims it.
    float2 moon_c = moon_centre(vp.x, vp.y, round_ph, round_n, moon_rise, moon_set);
    if (SEASON == 5) { float ey = moon_end_y() * vp.y; moon_c.y = ey + (moon_c.y - ey) * 0.88; }
    float moon_ph = (SEASON == 5 || SEASON == 7 || SEASON == 3 || SEASON == 1) ? 1.0 : moon_phase(round_n);
    float moon_R = SEASON == 5 ? HARVEST_MOON_RADIUS : moon_radius();
    float tt_moon = float(ts % 3600u) + fr;
    float2 spook = SEASON == 7 ? halloween_spook(ts, fr) : float2(0.0);   // x: the eerie mist, y: the pumpkin face
    // Damp air after (and just before the end of) rain. It leaves with the windows at the end of the round.
    float glow = SHOW_RAIN ? rain_glow(ts, fr, e_rain) * min(bgrowth, 1.0) : 0.0;
    // The dawn: after the moon has set the sky slowly lightens near the horizon, then goes dark again.
    float dawn_g = (round_ph - FADE_START) / (1.0 - FADE_START);   // 0 when the moon has set, 1 at the end of the round
    float dawn = smoothstep(-0.25, 0.45, dawn_g) * (1.0 - smoothstep(0.55, 1.0, dawn_g));
    float veil_fade = 1.0 - smoothstep(MOON_SET_START, FADE_START, round_ph);   // the halo shrinks with the moon
    float moon_base = min(sgrowth, 1.0) * moon_rise * (1.0 - 0.35 * moon_set);
    float moon_vis = moon_base * (1.0 - RAIN_MOON_DIM * saturate(rain_env));
    float star_dim = (SHOW_MOON || SEASON == 5)
        ? 1.0 - moon_wash(p, U, moon_c, moon_R, MOON_WASH * moon_ph * moon_vis, moon_ph) : 1.0;
    star_dim *= (1.0 - STAR_RAIN_DIM * saturate(rain_env)) * (1.0 - 0.45 * glow);
    if (g_scene == 4) star_dim *= HW_STAR_DIM;
    float sky_clear = (1.0 - saturate(rain_env * 2.0)) * act_gate;   // 0 under rain clouds, and when the round is opening or ending

    bool covered = false;
    if (g_scene == 2) {
        // The sea: below the horizon there is water, above it the sky.
        float hy = sea_horizon(vp.y, U);
        g_whale_moon = moon_vis * (0.3 + 0.7 * moon_ph) * smoothstep(hy - moon_R * U, hy + 2.0 * moon_R * U, moon_c.y);
        g_moon_gx = moon_c.x / U;
        if (p.y < hy) {
            float mstr = moon_vis * (0.3 + 0.7 * moon_ph) * smoothstep(hy - moon_R * U, hy + 2.0 * moon_R * U, moon_c.y);
            fx += sea_water(p, U, vp.x, vp.y, ts, fr, min(sgrowth, 1.0), bgrowth, beacon_on, act_gate,
                            moon_c, mstr, 1.0 - STAR_RAIN_DIM * saturate(rain_env), moon_R, rain_env, sky_clear, round_n);
            covered = true;
        } else {
            fx += sea_shore(p, U, vp.x, vp.y, ts, fr, bgrowth, beacon_on, act_gate, round_n);
        }
    } else if (g_scene == 1) {
        // The countryside: hills in front of a faintly glowing sky.
        float sky_h;
        fx += countryside(p, U, vp.x, vp.y, ts, fr, bgrowth, min(sgrowth, 1.0), act_gate, round_n,
                         moon_c.x / U, moon_vis * (0.3 + 0.7 * moon_ph) * smoothstep(0.28 * vp.y, 0.44 * vp.y, moon_c.y), covered, sky_h);
        // Stars fade out just above the hills, as they do near a real horizon.
        star_dim *= smoothstep(1.0, 0.09 * vp.y / U, sky_h);
    } else if (g_scene == 3) {
        // The mountains: jagged ridges, a camp, a stream.
        float sky_h;
        fx += mountain(p, U, vp.x, vp.y, ts, fr, camp_growth, min(sgrowth, 1.0), act_gate, round_n,
                       moon_c.x / U, moon_vis * (0.3 + 0.7 * moon_ph) * smoothstep(0.38 * vp.y, 0.54 * vp.y, moon_c.y),
                       saturate(rain_env), covered, sky_h);
        star_dim *= smoothstep(1.0, 0.09 * vp.y / U, sky_h);
    } else if (g_scene == 4) {
        // The highway: the road is in front, the far skyline stands on its edge.
        float by = hw_base(U);
        fx += highway(p, U, vp.x, vp.y, ts, fr, bgrowth, saturate(rain_env), act_gate, vp);
        if (p.y < by) {
            covered = true;
        } else {
            for (int layer = LAYERS - 1; layer >= 0; layer--) {
                LayerResult r = eval_layer(layer, float2(p.x, p.y - by), U, vp.y * HW_SKY_SCALE, ts, fr, tsec, bgrowth, beacon_on, low_first);
                g_bld_fx += r.flash;
                if (r.inside) {
                    g_bld_fx += r.light;
                    covered = true;
                    break;
                }
            }
        }
    } else {
        for (int layer = LAYERS - 1; layer >= 0; layer--) {
            LayerResult r = eval_layer(layer, p, U, vp.y, ts, fr, tsec, bgrowth, beacon_on, low_first);
            g_bld_fx += r.flash;
            if (r.inside) {
                g_bld_fx += r.light;
                covered = true;
                break;
            }
        }
    }

    // The sky is only visible where no building is in front of it.
    if (!covered) {
        if (SHOW_THUNDER && rain_env > 0.0) fx += thunder(p, vp.x, vp.y, ts, fr, rain_env);
        fx += star_at(p, U, vp.y, ts, fr, sgrowth) * star_dim;
        if (g_scene == 1 || g_scene == 2 || g_scene == 3) {
            // Far from the city lights: twice the stars, and some big ones.
            fx += star_at(p + float2(137.0, 59.0), U, vp.y, ts, fr, sgrowth) * (0.7 * star_dim);
            fx += big_stars(p, U, ts, fr, min(sgrowth, 1.0)) * star_dim;
        }
        if (g_riot > 0.0) fx += star_at(p + float2(311.0, 173.0), U, vp.y, ts, fr, sgrowth) * (RIOT_LAYER3 * g_riot * star_dim);
        if (SHOW_SHOOTING_STAR) fx += shooting_star(p, U, vp.x, vp.y, ts, fr, sky_clear);
        fx += command_star(p, U, vp.x, vp.y, ts, fr, cmd_running, cmd_age);
        if (SHOW_PLANE) fx += airplane(p, U, vp.x, vp.y, ts, fr) * sky_clear;
        fx += ufo(p, U, vp.x, vp.y, ts, fr) * sky_clear;
        Event e_aurora = make_event(ts, fr, AURORA_SLOT, min(AURORA_CHANCE * AURORA_RATE * (g_scene == 3 ? 3.0 : 1.0), 1.0), 180.0, 60.0, 9090u);
        if (SHOW_AURORA && g_scene != 4 && e_aurora.active) fx += aurora(p, vp.y, U, e_aurora.lt, event_env(e_aurora, 15.0) * min(sky_clear, 1.0 - saturate(rain_env * 4.0)), e_aurora.h);
        Event e_fire = make_event(ts, fr, FIREWORKS_SLOT, FIREWORKS_CHANCE, 40.0, 0.0, 4545u);
        if (SHOW_FIREWORKS && e_fire.active) fx += fireworks(p, U, vp.x, vp.y, e_fire.lt, e_fire.h) * sky_clear;
        if (SHOW_MOON) g_moon_fx += moon_veil(p, U, moon_c, moon_R, moon_base * veil_fade * (0.30 * saturate(rain_env) + 0.85 * glow));
        if (dawn > 0.0) g_moon_fx += dawn_glow(p, vp.x, vp.y, dawn * (1.0 - saturate(rain_env * 2.0)), dawn_g);
        if (SHOW_MOON && SEASON != 5) g_moon_fx += moon(p, U, moon_c, moon_ph, moon_vis, spook.y * smoothstep(0.3, 0.8, moon_vis), tt_moon);
        if (SEASON == 2) fx += new_year_fireworks(p, U, vp.x, vp.y, ts, fr) * sky_clear;
        if (SEASON == 3) fx += (valentine(p, U, vp.x, vp.y, ts, fr) + heart_stars(p, U, vp.x, vp.y, ts, fr) + heart_meteors(p, U, vp.x, vp.y, ts, fr)) * sky_clear;
        if (SEASON == 4) fx += tanabata(p, U, vp.x, vp.y, ts, fr, cyc_ph, min(sgrowth, 1.0)) * star_dim;
        if (SEASON == 5) g_moon_fx += harvest_moon(p, U, moon_c, moon_vis, ts, fr, saturate(rain_env));
        if (SEASON == 7) {
            float3 hw = halloween(p, U, vp.x, vp.y, ts, fr, moon_c, moon_R, spook.x * (1.0 - saturate(rain_env * 3.0)), spook.y * smoothstep(0.3, 0.8, moon_vis)) * act_gate;
            // Where the witch or the vampire passes, they hide what is behind them, the moon included.
            float hide = g_sil * act_gate;
            fx = fx * (1.0 - hide) + hw;
            g_bld_fx *= 1.0 - hide;
            g_moon_fx *= 1.0 - hide;
        }
        if (SEASON == 8) fx += (fireworks_festival(p, U, vp.x, vp.y, ts, fr) + meteor_shower(p, U, vp.x, vp.y, ts, fr)) * sky_clear;
    }

    if (g_scene != 4) fx += wet_mist(p, U, vp.x, vp.y, tt_moon, glow);

    // In front of everything, the skyline included. The sleigh flies over the roofs
    // and may cross right in front of the buildings.
    if (SEASON == 1) {
        // They go as soon as the rain starts (like the aurora), not only when the clouds are thick.
        float xm_clear = min(sky_clear, 1.0 - saturate(rain_env * 4.0));
        float xm_fade = xm_clear * min(sgrowth, 1.0) * xmas_sky_env(ts, fr);
        fx += snow_crystals(p, U, vp.x, vp.y, tt_moon, xm_fade);
        g_moon_fx += xmas_bokeh(p, U, vp.x, vp.y, tt_moon, xm_fade);
        fx += santa(p, U, vp.x, vp.y, ts, fr, moon_c, moon_R, moon_vis, xm_clear);
        g_moon_fx *= 1.0 - g_sil;   // where the sleigh crosses the moon, the moon's light is taken away
    }
    if (SEASON == 8 && FIREFLIES_IN_CITY && g_scene == 0) fx += fireflies(p, U, vp.y, ts, fr, min(sgrowth, 1.0));
    if (SEASON == 8 && (g_scene == 1 || g_scene == 3)) fx += fireflies_glow(p, U, vp.y, ts, fr, min(sgrowth, 1.0) * act_gate * (1.0 - saturate(rain_env * 4.0)));
    if (SEASON == 5) fx += susuki(p, U, vp.x, ts, fr, min(sgrowth, 1.0));
    if (SEASON == 6) fx += petals(p, U, vp.x, vp.y, ts, fr, min(sgrowth, 1.0)) + sakura_branches(p, U, vp.x, vp.y, ts, fr, min(sgrowth, 1.0));

    // The click star can sit anywhere, over the skyline too.
    if (CLICK_STAR) fx += click_star(p, U, vp, mouse_pos, mouse_held, t10) * click_vis;
    return fx;
}

// ---------------------------------------------------------------------------
// Entry point
// ---------------------------------------------------------------------------

// START_FUNCTION_SIGNATURE
public float4
fragment_main(
    // The color from the previous custom shader in this group or from the
    // backbuffer if this is the first shader in the group
    float4 color,

    // See types.slang for details on the data in this structure
    KittyTextures t,

    // See types.slang for details on the data in this structure
    KittyCustomShaderData d) {
    // END_FUNCTION_SIGNATURE

    // Draw only on pixels that still show the plain background, so that text
    // (and its anti-aliased edges) is never touched.
    float3 d1 = abs(color.rgb - d.background.rgb);
    float3 d2 = abs(color.rgb - d.active_window_background.rgb);
    float diff = min(max(d1.r, max(d1.g, d1.b)), max(d2.r, max(d2.g, d2.b)));
    float mask = 1.0 - smoothstep(0.004, 0.03, diff);
    if (mask <= 0.0) return color;

    float2 vp = float2(d.viewport_size_pixels);
    float2 p = t.pos * vp;   // pixels, origin at the bottom left
    float3 fx = scene(p, vp, d.timestamp_seconds, d.timestamp_fraction,
                      d.active_window_command_running, d.active_window_command_state_age,
                      d.mouse_pos, d.mouse_button_pressed.x, d.wrapped_time(10u));

    float dim = lerp(1.0, ALT_SCREEN_DIM, d.active_window_alternate_screen);
    // The moon's light, held back around text: look at a few rings of pixels around this
    // one and see how many of them are not plain background.
    // The lights of the buildings are held back around text in the same way, much harder.
    float3 mfx = g_moon_fx;
    float3 bfx = g_bld_fx;
    bool shade_moon = TEXT_SHADE_STRENGTH > 0.0 && max(mfx.r, max(mfx.g, mfx.b)) > 0.02;
    bool shade_bld = BUILDING_SHADE_STRENGTH > 0.0 && max(bfx.r, max(bfx.g, bfx.b)) > 0.02;
    if (shade_moon || shade_bld) {
        float2 px = 1.0 / vp;
        float text = 0.0;
        float n = 0.0;
        for (int ring = 0; ring < 3; ring++) {
            float r = 2.0 * float(ring + 1) * TEXT_SHADE_RADIUS;
            int cnt = ring == 0 ? 6 : 8;
            for (int k = 0; k < cnt; k++) {
                float a = 6.2831853 * float(k) / float(cnt);
                float3 c = t.backbuffer.Sample(t.pos + float2(cos(a), sin(a)) * r * px).rgb;
                float3 e1 = abs(c - d.background.rgb);
                float3 e2 = abs(c - d.active_window_background.rgb);
                float df = min(max(e1.r, max(e1.g, e1.b)), max(e2.r, max(e2.g, e2.b)));
                text += smoothstep(0.004, 0.03, df);
                n += 1.0;
            }
        }
        float share = text / n;
        if (shade_moon) mfx *= 1.0 - TEXT_SHADE_STRENGTH * saturate(share * TEXT_SHADE_GAIN);
        if (shade_bld) bfx *= 1.0 - BUILDING_SHADE_STRENGTH * saturate(share * BUILDING_SHADE_GAIN);
    }
    // The building lights go back with the rest of the picture, so that the palette sees them
    // together with it and nothing changes where there is no text.
    fx += bfx;
    float ps = PALETTE_STRENGTH[PALETTE];
    float pm = (SEASON == 3 || SEASON == 5 || SEASON == 7) ? ps * PALETTE_SEASON_MOON : ps;
    // Small patches of the picture (a window, a lamp, a few stars) each pick their own neon colour in
    // Cyber; they stay the same as long as the round does.
    float2 cell = floor(p / 8.0);
    float hcell = rnd(hash3(uint(int(cell.x) + 4096), uint(int(cell.y) + 4096), g_round_n + 9100u), 0u);
    float3 add = (palette_grade(fx, ps, hcell) + palette_grade(mfx, pm, 0.0)) * (BRIGHTNESS * mask * dim);
    float3 rgb = color.rgb + add;
    // With a translucent window the background pixels are see-through, which
    // would make the dots see-through as well. Make lit pixels opaque.
    float alpha = max(color.a, saturate(max(add.r, max(add.g, add.b)) * 3.0));
    return float4(rgb, alpha);
}
