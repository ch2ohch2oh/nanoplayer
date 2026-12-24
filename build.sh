#!/bin/bash
# Builds dist/NanoPlayer.app. Pass --deps to download libmpv and its libraries again.
set -euo pipefail
cd "$(dirname "$0")"

# Homebrew's libraries for the oldest macOS it still builds mpv for.
TAG=arm64_sequoia
DEPS=.deps/lib
LICENSES=.deps/licenses
APP=dist/NanoPlayer.app

collect=0
for arg in "$@"; do
    case "$arg" in
        --deps) collect=1 ;;
        *) echo "usage: $0 [--deps]" >&2; exit 2 ;;
    esac
done
[ -f "$DEPS/libmpv.2.dylib" ] && [ -f "$LICENSES/SOURCES.txt" ] || collect=1

is_system() { case "$1" in /usr/lib/*|/System/*) return 0 ;; *) return 1 ;; esac; }
install_id() { otool -D "$1" | tail -n 1; }
# Weak and optional links are listed too; the first line is the file name.
links() { otool -L "$1" | awk 'NR > 1 { print $1 }'; }
rpaths() { otool -l "$1" | awk '$1 == "cmd" { r = ($2 == "LC_RPATH") } r && $1 == "path" { print $2 }'; }

# download PACKAGE DIR: puts a Homebrew package in DIR, after checking its checksum.
download() {
    local info="$2.json" archive="$2.tar.gz" file="bottle.stable.files.$TAG" url sum
    curl -fsSL --retry 3 "https://formulae.brew.sh/api/formula/${1//@/%40}.json" -o "$info"
    url="$(plutil -extract "$file.url" raw "$info")" || { echo "no $TAG build of $1" >&2; return 1; }
    sum="$(plutil -extract "$file.sha256" raw "$info")"
    # The registry wants a token but takes this public one.
    curl -fsSL --retry 3 -H "Authorization: Bearer QQ==" "$url" -o "$archive"
    echo "$sum  $archive" | shasum -a 256 -c --quiet - >&2
    mkdir "$2"
    tar -xzf "$archive" -C "$2" --strip-components 2
}

# locate REF PACKAGE: which package and file REF means when a library in PACKAGE loads it.
locate() {
    local path
    case "$1" in
        @@HOMEBREW_PREFIX@@/opt/*) path="${1#@@HOMEBREW_PREFIX@@/opt/}"; echo "${path%%/*} ${path#*/}" ;;
        @@HOMEBREW_CELLAR@@/*) path="${1#@@HOMEBREW_CELLAR@@/}"; echo "${path%%/*} ${path#*/*/}" ;;
        @rpath/*|@loader_path/*) echo "$2 lib/${1#@*/}" ;;
        *) echo "cannot resolve $1 (needed by $2)" >&2; return 1 ;;
    esac
}

# credit PACKAGE DIR OUT: copies the package's license files, and notes where its source is.
credit() {
    local info="$2.json" field
    field() { plutil -extract "$1" raw "$info"; }
    mkdir -p "$3/$1"
    find "$2" -maxdepth 1 ! -type d \( -iname 'COPYING*' -o -iname 'LICEN[SC]E*' -o -iname 'COPYRIGHT*' -o -iname 'NOTICE*' \) \
        -exec cp -L {} "$3/$1/" \;
    if [ -z "$(ls "$3/$1")" ]; then
        # glib's package has no license text, but FFmpeg's has the same one.
        case "$(field license)" in
            LGPL-2.1-*) cp "$3/ffmpeg/COPYING.LGPLv2.1" "$3/$1/" ;;
            *) echo "no license text for $1" >&2; return 1 ;;
        esac
    fi
    {
        echo "$1 $(field versions.stable)"
        echo "  License: $(field license)"
        echo "  Source:  $(field urls.stable.url)"
        echo "  Recipe:  https://github.com/Homebrew/homebrew-core/blob/$(field tap_git_head)/$(field ruby_source_path)"
        echo
    } >> "$3/SOURCES.txt"
}

collect_deps() {
    local work=.deps/work queue package path file name ref target rp i=0
    rm -rf "$work"
    mkdir -p "$work/packages" "$work/lib" "$work/licenses"
    printf '%s\n' "NanoPlayer includes these libraries, unchanged apart from where they look for each other." \
        "Each one's source code is at the Source link. The Recipe shows how Homebrew built it," \
        "with any patches. Their license texts are in the folders beside this file." "" > "$work/licenses/SOURCES.txt"
    queue=("mpv lib/libmpv.2.dylib")
    while [ "$i" -lt "${#queue[@]}" ]; do
        read -r package path <<< "${queue[$i]}"; i=$((i + 1))
        name="$(basename "$path")"
        [ -e "$work/lib/$name" ] && continue
        if [ ! -d "$work/packages/$package" ]; then
            echo "Downloading $package"
            download "$package" "$work/packages/$package"
            credit "$package" "$work/packages/$package" "$work/licenses"
        fi
        file="$work/packages/$package/$path"
        cp "$file" "$work/lib/$name"
        chmod u+w "$work/lib/$name"
        local args=(-id "@rpath/$name")
        while IFS= read -r ref; do
            if is_system "$ref" || [ "$ref" = "$(install_id "$file")" ]; then continue; fi
            target="$(locate "$ref" "$package")"
            args+=(-change "$ref" "@rpath/$(basename "$ref")")
            queue+=("$target")
        done <<< "$(links "$file")"
        while IFS= read -r rp; do
            [ -z "$rp" ] || args+=(-delete_rpath "$rp")
        done <<< "$(rpaths "$file" | sort -u)"
        # The signature this breaks is replaced just below.
        install_name_tool "${args[@]}" "$work/lib/$name" 2> >(grep -v 'will invalidate the code signature' >&2 || true)
        codesign --force --sign - "$work/lib/$name" 2>/dev/null
    done
    rm -rf "$DEPS" "$LICENSES"
    mv "$work/lib" "$DEPS"
    mv "$work/licenses" "$LICENSES"
    rm -rf "$work"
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
cp -R "$LICENSES" "$APP/Contents/Resources/Licenses"
cp LICENSE "$APP/Contents/Resources/Licenses/NanoPlayer.txt"

# The app needs the newest macOS that any of its libraries was built for.
MIN="$(for f in "$APP"/Contents/Frameworks/*.dylib; do
    otool -l "$f" | awk '$1 == "cmd" { b = ($2 == "LC_BUILD_VERSION") } b && $1 == "minos" { print $2 }'
done | sort -V | tail -n 1)"
plutil -replace LSMinimumSystemVersion -string "$MIN" "$APP/Contents/Info.plist"

# The bundle must be self-contained.
if otool -L "$APP/Contents/MacOS/NanoPlayer" "$APP"/Contents/Frameworks/*.dylib | grep -E '^[[:space:]]+(/opt/|/usr/local/|@@)'; then
    echo "bundle still links to Homebrew" >&2; exit 1
fi

codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
echo "Built $APP for macOS $MIN and later"
