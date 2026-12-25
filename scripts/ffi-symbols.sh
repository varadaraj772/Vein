#!/bin/sh
# Lists in package.blood every class, selector and C function that cocoa.blood binds.
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
sed -nE -e 's/.*@objc(_class)?\("([^"]*)"\).*/\2/p' -e 's/.*= "([a-z][A-Za-z_]*)";$/\1/p' cocoa.blood |
    LC_ALL=C sort -u | sed 's/.*/            "&",/' >"$work/symbols"
awk -v symbols="$work/symbols" '
    /symbols: \[/ { print; while ((getline line < symbols) > 0) print line; skip = 1; next }
    skip && $1 == "]," { skip = 0 }
    !skip { print }
' package.blood >"$work/package.blood"
cat "$work/package.blood" >package.blood
