# syntax=docker/dockerfile:1

# Odin has no stable release yet, so the compiler and the raylib/raygui versions
# that belong to it are pinned here. To upgrade, change them all together.

# ---------------------------------------------------------------- toolchain
FROM debian:trixie-slim AS toolchain

ARG ODIN_VERSION=dev-2026-12
ARG ODIN_SHA256_AMD64=ba6a84b22abf05827792352b859a573ddca5c25c7fd1743ca9194609b11fec01
ARG ODIN_SHA256_ARM64=5355be842234b095c9ba3389f41f269aa8f207046b0027de263fec18f106d935
# set by docker to the architecture that is being built
ARG TARGETARCH

# Odin links with clang, the other development packages are needed to build raylib
RUN apt-get update \
	&& apt-get install -y --no-install-recommends \
		binutils ca-certificates clang curl libc6-dev make \
		libx11-dev libxcursor-dev libxi-dev libxinerama-dev libxrandr-dev \
		libwayland-bin libwayland-dev libxkbcommon-dev \
	&& rm -rf /var/lib/apt/lists/*

RUN set -eu; \
	case "$TARGETARCH" in \
		amd64) sha256="$ODIN_SHA256_AMD64" ;; \
		arm64) sha256="$ODIN_SHA256_ARM64" ;; \
		*) echo "unsupported architecture: $TARGETARCH" >&2; exit 1 ;; \
	esac; \
	curl -fsSL -o /tmp/odin.tar.gz \
		"https://github.com/odin-lang/Odin/releases/download/${ODIN_VERSION}/odin-linux-${TARGETARCH}-${ODIN_VERSION}.tar.gz"; \
	echo "$sha256  /tmp/odin.tar.gz" | sha256sum -c -; \
	mkdir /opt/odin; \
	tar -xzf /tmp/odin.tar.gz -C /opt/odin --strip-components=1; \
	rm /tmp/odin.tar.gz
ENV ODIN_ROOT=/opt/odin PATH="/opt/odin:${PATH}"

# The raylib that ships with Odin only supports X11, and raygui is missing on Linux.
# Build raylib 6.2 with both X11 and Wayland, and raygui 5.0 to go with it.
ADD --checksum=sha256:46d2b8ab1960480d197d84e6d01620c1d920603c2970169c8964d5e6f7a1085a \
	https://github.com/raysan5/raylib/archive/02566453880e06bec97f5b8160fa6fe1e98397ca.tar.gz /tmp/raylib.tar.gz
ADD --checksum=sha256:9428525eef081eaec45f8fedbb68199bcbe876f2ce927d5e2a69e811a01ae3a9 \
	https://raw.githubusercontent.com/raysan5/raygui/020a61bebcbe288b4414de3416e219ef40af847a/src/raygui.h /tmp/raygui.h
RUN set -eu; \
	mkdir /tmp/raylib; \
	tar -xzf /tmp/raylib.tar.gz -C /tmp/raylib --strip-components=1; \
	make -C /tmp/raylib/src -j"$(nproc)" CC=clang \
		PLATFORM=PLATFORM_DESKTOP_GLFW GLFW_LINUX_ENABLE_X11=TRUE GLFW_LINUX_ENABLE_WAYLAND=TRUE; \
	case "$TARGETARCH" in \
		amd64) directory=linux ;; \
		arm64) directory=linux-arm64 ;; \
	esac; \
	cp /tmp/raylib/src/libraylib.a "$ODIN_ROOT/vendor/raylib/$directory/libraylib.a"; \
	clang -O2 -DRAYGUI_IMPLEMENTATION -I/tmp/raylib/src -x c -c /tmp/raygui.h -o /tmp/raygui.o; \
	ar rcs /usr/local/lib/libraygui.a /tmp/raygui.o; \
	rm -rf /tmp/raylib /tmp/raylib.tar.gz /tmp/raygui.h /tmp/raygui.o

WORKDIR /src

# ---------------------------------------------------------------- build and test
FROM toolchain AS build
COPY . .
RUN odin test eikonal -out:/tmp/tests -define:ODIN_TEST_FANCY=false
RUN mkdir -p out && odin build . -o:speed -out:out/eikonal

# ---------------------------------------------------------------- visualizer
FROM debian:trixie-slim AS app
# raylib loads most of these at runtime: OpenGL, then X11, then Wayland
RUN apt-get update \
	&& apt-get install -y --no-install-recommends \
		libegl-mesa0 libegl1 libgl1 libgl1-mesa-dri libglx-mesa0 \
		libx11-6 libxcursor1 libxext6 libxi6 libxinerama1 libxrandr2 libxrender1 \
		libdecor-0-0 libdecor-0-plugin-1-cairo libwayland-client0 libwayland-cursor0 \
		libwayland-egl1 libxkbcommon0 xkb-data \
	&& rm -rf /var/lib/apt/lists/*
COPY --from=build /src/out/eikonal /usr/local/bin/eikonal
CMD ["eikonal"]
