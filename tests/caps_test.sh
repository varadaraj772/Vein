#!/bin/sh
# Shows that the packages under pkg/, which read what sites send, cannot reach files, the network, the
# environment or C.
#
# `caps: []` alone does not show it: such a package may still use access that its caller holds, if its
# function says `needs { ... }`. So this checks three things:
#  1. the compiler refuses access that a function uses without saying so,
#  2. the compiler refuses access that a package gives itself,
#  3. no function in these packages says it needs anything.
# For 1 and 2, each case adds one function to a copy of one package.
set -eu
cd "$(dirname "$0")/.."
BLOOD="${BLOOD:-$HOME/.blood/bin/blood}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

mkdir "$work/clean"
cp -R pkg "$work/clean/pkg"
find "$work/clean" -name '*_tests.blood' -delete
sed -i '' '/test_deps:/d' "$work"/clean/pkg/*/package.blood
# Packages from elsewhere, at the versions the lock names.
cp package.lock "$work/clean/"
if [ -d .blood/pkgs ]; then mkdir "$work/clean/.blood"; cp -R .blood/pkgs "$work/clean/.blood/pkgs"; fi
printf 'Workspace {\n    members: ["pkg/*"]\n    toolchain: "0.0.22"\n}\n' >"$work/clean/workspace.blood"

# check NAME: the compiler's verdict on that copy.
check() { (cd "$work/$1" && "$BLOOD" check --no-color >"$work/$1.txt" 2>&1); }

# refused PACKAGE CASE CODE
refused() {
    name="$1-$2"
    cp -R "$work/clean" "$work/$name"
    printf 'namespace %s;\n\n%s\n' "$1" "$3" >"$work/$name/pkg/$1/forbidden.blood"
    if check "$name"; then
        echo "FAIL: $1 can use $2" | tee -a "$work/failures"
    elif ! grep -q "rejected service_wiring.*$1.forbidden" "$work/$name.txt"; then
        echo "FAIL: $1, $2: refused for another reason" | tee -a "$work/failures"
        cat "$work/$name.txt"
    fi
}

: >"$work/failures"
check clean || { echo "FAIL: the packages do not pass as they are"; cat "$work/clean.txt"; exit 1; }
for package in $(ls pkg); do
    (
        refused "$package" files 'pub fn forbidden() -> bool fails { std.sys.IoError } { std.sys.Fs.exists("/etc/hosts")? }'
        refused "$package" own-files 'pub fn forbidden() -> bool fails { std.sys.IoError } { provide { std.sys.SystemFs } { std.sys.Fs.exists("/etc/hosts")? } }'
        refused "$package" environment 'pub fn forbidden() -> Option<str> { std.sys.Env.var("HOME") }'
        refused "$package" own-environment 'pub fn forbidden() -> Option<str> { provide { std.sys.SystemEnv } { std.sys.Env.var("HOME") } }'
        refused "$package" own-network 'pub fn forbidden() { provide { std.sys.Net.Live } { } }'
        refused "$package" own-C 'pub extern service C { fn getpid() -> i32 = "getpid"; }
pub fn forbidden() -> i32 { provide { C } { C.getpid() } }'
    ) &
done
wait

for package in $(ls pkg); do
    grep -q '^    caps: \[\]$' "pkg/$package/package.blood" || fail_caps="${fail_caps:-} $package"
    ! grep -q 'ffi' "pkg/$package/package.blood" || fail_caps="${fail_caps:-} $package"
done
[ -z "${fail_caps:-}" ] || echo "FAIL: not 'caps: []' without FFI:$fail_caps" | tee -a "$work/failures"
# Code only: a comment may use the word.
if grep -rnE '^[^/"]*\b(needs \{|provide \{|extern )' "$work/clean/pkg" --include='*.blood'; then
    echo "FAIL: a package asks for access" | tee -a "$work/failures"
fi

[ ! -s "$work/failures" ] || { echo "FAIL: caps"; exit 1; }
echo "PASS: caps"
