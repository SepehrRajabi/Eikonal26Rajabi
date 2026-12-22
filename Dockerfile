# ---------------------------------------------------------------- toolchain
FROM debian:trixie-20261218-slim AS toolchain
# The versions of Odin, raylib and raygui are pinned in this script.
COPY ci/install_toolchain.sh /tmp/
RUN sh /tmp/install_toolchain.sh && rm -rf /tmp/install_toolchain.sh /var/lib/apt/lists/*
ENV ODIN_ROOT=/opt/odin PATH="/opt/odin:${PATH}"

WORKDIR /src

# ---------------------------------------------------------------- build and test
FROM toolchain AS build
COPY . .
RUN odin test eikonal -out:/tmp/tests -define:ODIN_TEST_FANCY=false
RUN mkdir -p out && odin build . -o:speed -out:out/eikonal

# ---------------------------------------------------------------- visualizer
FROM debian:trixie-20261218-slim AS app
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
