#!/bin/bash
# Builds dist/NanoPlayer.app. Pass --deps to collect libmpv and its libraries again.
set -euo pipefail
cd "$(dirname "$0")"

SRC="$(brew --prefix 2>/dev/null || echo /opt/homebrew)/lib/libmpv.2.dylib"
DEPS=.deps/lib
APP=dist/NanoPlayer.app

collect=0
for arg in "$@"; do
    case "$arg" in
        --deps) collect=1 ;;
        *) echo "usage: $0 [--deps]" >&2; exit 2 ;;
    esac
done
[ -f "$DEPS/libmpv.2.dylib" ] || collect=1

is_system() { case "$1" in /usr/lib/*|/System/*) return 0 ;; *) return 1 ;; esac; }
install_id() { otool -D "$1" | tail -n 1; }
# Weak and optional links are listed too; the first line is the file name.
links() { otool -L "$1" | awk 'NR > 1 { print $1 }'; }
rpaths() { otool -l "$1" | awk '$1 == "cmd" { r = ($2 == "LC_RPATH") } r && $1 == "path" { print $2 }'; }

# resolve REF FILE: the real file that REF means when FILE loads it.
resolve() {
    local dir candidate rp
    dir="$(dirname "$2")"
    case "$1" in
        @loader_path/*) candidate="$dir/${1#@loader_path/}" ;;
        @rpath/*)
            candidate=""
            while IFS= read -r rp; do
                [ -n "$rp" ] || continue
                rp="${rp/#@loader_path/$dir}"
                if [ -e "$rp/${1#@rpath/}" ]; then candidate="$rp/${1#@rpath/}"; break; fi
            done <<< "$(rpaths "$2")"
            [ -n "$candidate" ] || candidate="$dir/${1#@rpath/}"
            ;;
        *) candidate="$1" ;;
    esac
    [ -e "$candidate" ] || { echo "cannot resolve $1 (needed by $2)" >&2; return 1; }
    realpath "$candidate"
}

collect_deps() {
    local tmp=.deps/lib.new queue file name ref target id rp i=0
    [ -e "$SRC" ] || { echo "libmpv not found; run: brew install mpv" >&2; return 1; }
    rm -rf "$tmp"
    mkdir -p "$tmp"
    queue=("$(realpath "$SRC")")
    while [ "$i" -lt "${#queue[@]}" ]; do
        file="${queue[$i]}"; i=$((i + 1))
        id="$(install_id "$file")"
        name="$(basename "$id")"
        [ -e "$tmp/$name" ] && continue
        cp "$file" "$tmp/$name"
        chmod u+w "$tmp/$name"
        local args=(-id "@rpath/$name")
        while IFS= read -r ref; do
            if is_system "$ref" || [ "$ref" = "$id" ]; then continue; fi
            target="$(resolve "$ref" "$file")"
            args+=(-change "$ref" "@rpath/$(basename "$(install_id "$target")")")
            queue+=("$target")
        done <<< "$(links "$file")"
        while IFS= read -r rp; do
            [ -z "$rp" ] || args+=(-delete_rpath "$rp")
        done <<< "$(rpaths "$file" | sort -u)"
        # The signature this breaks is replaced just below.
        install_name_tool "${args[@]}" "$tmp/$name" 2> >(grep -v 'will invalidate the code signature' >&2 || true)
        codesign --force --sign - "$tmp/$name" 2>/dev/null
    done
    rm -rf "$DEPS"
    mv "$tmp" "$DEPS"
    echo "Collected $(ls "$DEPS" | wc -l | tr -d ' ') libraries into $DEPS"
}

if [ "$collect" = 1 ]; then collect_deps; fi

swift build -c release
BIN="$(swift build -c release --show-bin-path)/NanoPlayer"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/NanoPlayer"
cp "$DEPS"/*.dylib "$APP/Contents/Frameworks/"
cp -R Resources/. "$APP/Contents/Resources/"
mv "$APP/Contents/Resources/Info.plist" "$APP/Contents/Info.plist"

# The app needs the newest macOS that any of its libraries was built for.
MIN="$(for f in "$APP"/Contents/Frameworks/*.dylib; do
    otool -l "$f" | awk '$1 == "cmd" { b = ($2 == "LC_BUILD_VERSION") } b && $1 == "minos" { print $2 }'
done | sort -V | tail -n 1)"
plutil -replace LSMinimumSystemVersion -string "$MIN" "$APP/Contents/Info.plist"

# The bundle must be self-contained.
if otool -L "$APP/Contents/MacOS/NanoPlayer" "$APP"/Contents/Frameworks/*.dylib | grep -E '^[[:space:]]+(/opt/|/usr/local/)'; then
    echo "bundle still links to Homebrew" >&2; exit 1
fi

codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
echo "Built $APP"
