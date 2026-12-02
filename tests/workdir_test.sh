#!/bin/sh
# gag_workdir: which directory git will run in, from a `cd <dir>` or `git -C <dir>`
# prefix. Sandboxed HOME.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
pass=0; fail=0
sandbox=$(mktemp -d "${TMPDIR:-/tmp}/gag-wtest.XXXXXX")
trap 'rm -rf "$sandbox"' EXIT
sandbox=$(cd "$sandbox" && pwd)   # the form pwd prints, so fallback paths compare equal
export HOME="$sandbox/home"
mkdir -p "$HOME/in home" "$sandbox/plain" "$sandbox/with space" "$sandbox/cwd"
. "$root/core/lib.sh"

cwd="$sandbox/cwd"
w() { # <name> <want-dir> <cmd>
    got=$(cd "$cwd" && gag_workdir "$3")
    if [ "$got" = "$2" ]; then pass=$((pass+1)); else
        fail=$((fail+1)); echo "FAIL: $1 (want $2 got $got)"; fi
}

# An unquoted directory
w "cd plain"                    "$sandbox/plain"      "cd $sandbox/plain && git status"
w "cd plain with ;"             "$sandbox/plain"      "cd $sandbox/plain; git status"
w "-C plain"                    "$sandbox/plain"      "git -C $sandbox/plain status"
w "cd ~/dir"                    "$HOME/in home"       "cd ~/in\\ home && git status"
w "no prefix: current dir"      "$cwd"                "git status"
w "empty command: current dir"  "$cwd"                ""
w "missing dir: current dir"    "$cwd"                "cd $sandbox/nope && git status"
w "cd not first: current dir"   "$cwd"                "echo hi && cd $sandbox/plain && git status"
w "cd wins over -C"             "$sandbox/plain"      "cd $sandbox/plain && git -C $sandbox/with\\ space status"

# A directory with a space: quoted, or the space escaped with a backslash
w "cd double-quoted, a space"   "$sandbox/with space" "cd \"$sandbox/with space\" && git status"
w "cd single-quoted, a space"   "$sandbox/with space" "cd '$sandbox/with space' && git status"
w "cd escaped space"            "$sandbox/with space" "cd $sandbox/with\\ space && git status"
w "-C double-quoted, a space"   "$sandbox/with space" "git -C \"$sandbox/with space\" status"
w "-C single-quoted, a space"   "$sandbox/with space" "git -C '$sandbox/with space' status"
w "-C escaped space"            "$sandbox/with space" "git -C $sandbox/with\\ space status"
w "cd quoted then ;"            "$sandbox/with space" "cd \"$sandbox/with space\"; git status"
w "cd quoted, missing dir"      "$cwd"                "cd \"$sandbox/nope here\" && git status"
w "-C quoted, missing dir"      "$cwd"                "git -C \"$sandbox/nope here\" status"
w "-C quoted, then more args"   "$sandbox/with space" "git -C \"$sandbox/with space\" commit -m \"x y\""

echo "workdir: pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
