#!/bin/sh
# Runs every test on LuaJIT and on elune (the game's Lua 5.1).
# From anywhere: tests/run_both.sh
cd "$(dirname "$0")/.." || exit 1
# The WoW folder is the closest parent folder that holds ThirdParty/.
WOW_FOLDER="$(while [ ! -d ThirdParty ] && [ "$PWD" != / ]; do cd ..; done; pwd)"
ELUNE="${ELUNE:-$WOW_FOLDER/ThirdParty/elune/build/linux/bin/Release/lua5.1}"
echo "== luajit =="
luajit tests/run.lua || exit 1
echo "== elune =="
[ -x "$ELUNE" ] || { echo "elune not found at $ELUNE" >&2; exit 2; }
"$ELUNE" tests/run.lua
