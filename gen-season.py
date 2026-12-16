#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Picks the season from today's date, so SEASON in starry-night.slang does not
# have to be changed by hand.
#
# In kitty.conf (and do not have a custom_shaders line of your own):
#     geninclude gen-season.py
# Put this file next to kitty.conf and make it executable (chmod +x gen-season.py).
# To stay on one season all year, set FIXED_SEASON below.
#
# kitty runs the script whenever it reads its configuration, that is when kitty
# starts and when you reload the config, and reads what it prints as part of the
# configuration. The script writes shaders/auto-season.pipeline and prints the
# line that selects it.
#
# For testing, these environment variables are read when kitty starts:
#     STARRY_SEASON=3        force a season (0 to 8)
#     STARRY_SCENE=2         choose the scene (0 city, 1 countryside, 2 sea, 3 mountains, 4 highway; -1 takes turns)
#     STARRY_TEST_RATE=20    everything comes 20 times as often (TEST_RATE)
#     STARRY_TEST_ALWAYS=1   every visitor comes in every slot (TEST_ALWAYS)
#     STARRY_MOON=0          no moon in any round (1 = a moon in every round)
# For example:  STARRY_SEASON=7 STARRY_TEST_RATE=20 kitty
import datetime
import os
import sys

CLICK_ANIMATION = True   # use the click star that flashes at the moment of the click
FIXED_SEASON = None      # set 0 to 8 to stay on one season instead of following the date


def season_for(day):
    md = (day.month, day.day)
    if (12, 20) <= md <= (12, 25):
        return 1   # Christmas
    if md >= (12, 26) or md <= (1, 7):
        return 2   # New Year
    if md == (2, 14):
        return 3   # Valentine
    if (3, 20) <= md <= (4, 15):
        return 6   # Sakura
    if (7, 1) <= md <= (7, 7):
        return 4   # Tanabata
    if (7, 8) <= md <= (8, 31):
        return 8   # Summer
    if (9, 10) <= md <= (10, 10):
        return 5   # Tsukimi
    if (10, 20) <= md <= (10, 31):
        return 7   # Halloween
    return 0


def number(text, default):
    try:
        return float(text)
    except ValueError:
        return default


def main():
    forced = os.environ.get("STARRY_SEASON", "")
    if forced.isdigit():
        season = int(forced)
    elif FIXED_SEASON is not None:
        season = FIXED_SEASON
    else:
        season = season_for(datetime.date.today())
    scene = os.environ.get("STARRY_SCENE", "")
    scene = int(scene) if scene.lstrip("-").isdigit() else None
    rate = number(os.environ.get("STARRY_TEST_RATE", ""), 1.0)
    always = os.environ.get("STARRY_TEST_ALWAYS", "") not in ("", "0")
    moon = os.environ.get("STARRY_MOON", "")
    moon = int(moon) if moon in ("0", "1") else None

    lines = ["# Written by gen-season.py. Do not edit.",
             "var int SEASON = %d" % season,
             "var float TEST_RATE = %s" % repr(float(rate)),
             "var bool TEST_ALWAYS = %s" % ("true" if always else "false")]
    if scene is not None:
        lines += ["var int SCENE = %d" % scene]
    if moon is not None:
        lines += ["var int MOON_FORCE = %d" % moon]
    if CLICK_ANIMATION:
        lines += ["var bool CLICK_STAR = false"]
    lines += ["startgroup", "    shaders starry-night", "endgroup"]
    if CLICK_ANIMATION:
        lines += ["startgroup",
                  "    animation_start pointer-left-button-press",
                  "    animation_stop 2500",
                  "    animation_curve ease-out",
                  "    animation_step 16",
                  "    shaders click-star",
                  "endgroup"]

    config_dir = os.environ.get("KITTY_CONFIG_DIRECTORY") or os.path.expanduser("~/.config/kitty")
    path = os.path.join(config_dir, "shaders", "auto-season.pipeline")
    with open(path, "w") as f:
        f.write("\n".join(lines) + "\n")
    sys.stdout.write("custom_shaders auto-season.pipeline\n")


main()
