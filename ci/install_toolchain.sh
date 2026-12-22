#!/bin/sh
# Install Odin, raylib and raygui on Debian 13 (amd64 or arm64). Must run as root.
#
# Odin has no stable release yet, so the compiler and the raylib/raygui versions that
# belong to it are pinned here, for both the Dockerfile and the GitLab pipeline. To
# upgrade, change them all together. Every download is verified by its checksum.
set -eu

ODIN_VERSION=dev-2026-12
ODIN_SHA256_AMD64=ba6a84b22abf05827792352b859a573ddca5c25c7fd1743ca9194609b11fec01
ODIN_SHA256_ARM64=5355be842234b095c9ba3389f41f269aa8f207046b0027de263fec18f106d935

# raylib 6.2
RAYLIB_COMMIT=02566453880e06bec97f5b8160fa6fe1e98397ca
RAYLIB_SHA256=46d2b8ab1960480d197d84e6d01620c1d920603c2970169c8964d5e6f7a1085a

# raygui 5.0
RAYGUI_COMMIT=020a61bebcbe288b4414de3416e219ef40af847a
RAYGUI_SHA256=9428525eef081eaec45f8fedbb68199bcbe876f2ce927d5e2a69e811a01ae3a9

ODIN_ROOT="${ODIN_ROOT:-/opt/odin}"
LIBRARY_DIR="${LIBRARY_DIR:-/usr/local/lib}"

arch="$(dpkg --print-architecture)"
case "$arch" in
	amd64) odin_sha256="$ODIN_SHA256_AMD64"; raylib_dir=linux ;;
	arm64) odin_sha256="$ODIN_SHA256_ARM64"; raylib_dir=linux-arm64 ;;
	*) echo "unsupported architecture: $arch" >&2; exit 1 ;;
esac

# Odin links with clang, the other development packages are needed to build raylib
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq --no-install-recommends \
	binutils ca-certificates clang curl libc6-dev make \
	libx11-dev libxcursor-dev libxi-dev libxinerama-dev libxrandr-dev \
	libwayland-bin libwayland-dev libxkbcommon-dev

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# download <url> <sha256> <file>
download() {
	curl -fsSL --retry 3 -o "$3" "$1"
	echo "$2  $3" | sha256sum -c -
}

download "https://github.com/odin-lang/Odin/releases/download/$ODIN_VERSION/odin-linux-$arch-$ODIN_VERSION.tar.gz" \
	"$odin_sha256" "$work/odin.tar.gz"
mkdir -p "$ODIN_ROOT"
tar -xzf "$work/odin.tar.gz" -C "$ODIN_ROOT" --strip-components=1

# The raylib that ships with Odin only supports X11, and raygui is missing on Linux.
# Build raylib with both X11 and Wayland, and raygui to go with it.
download "https://github.com/raysan5/raylib/archive/$RAYLIB_COMMIT.tar.gz" \
	"$RAYLIB_SHA256" "$work/raylib.tar.gz"
mkdir "$work/raylib"
tar -xzf "$work/raylib.tar.gz" -C "$work/raylib" --strip-components=1
make -C "$work/raylib/src" -j"$(nproc)" CC=clang PLATFORM=PLATFORM_DESKTOP_GLFW \
	GLFW_LINUX_ENABLE_X11=TRUE GLFW_LINUX_ENABLE_WAYLAND=TRUE
cp "$work/raylib/src/libraylib.a" "$ODIN_ROOT/vendor/raylib/$raylib_dir/libraylib.a"

download "https://raw.githubusercontent.com/raysan5/raygui/$RAYGUI_COMMIT/src/raygui.h" \
	"$RAYGUI_SHA256" "$work/raygui.h"
clang -O2 -DRAYGUI_IMPLEMENTATION -I"$work/raylib/src" -x c -c "$work/raygui.h" -o "$work/raygui.o"
mkdir -p "$LIBRARY_DIR"
ar rcs "$LIBRARY_DIR/libraygui.a" "$work/raygui.o"

echo "installed Odin $ODIN_VERSION in $ODIN_ROOT"
