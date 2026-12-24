# Eikonal Equation Visualization

---
Scientific Computing (Advanced Extensions) Project Winter Semester 2026/2027 Uni Göttingen.
This project can be seen as the spiritual successor to my [Path-Finding-Visualizer](https://github.com/SepehrRajabi/Path-Finding-Visualizer)

## Table of Contents

- [Screenshots](#screenshots)
- [Overview](#overview)
- [Requirements](#requirements)
- [Build and Run](#build-and-run)
- [Docker](#docker)
- [Controls](#controls)
- [Tests](#tests)
- [Continuous Integration](#continuous-integration)
- [Project Structure](#project-structure)
- [Using the Solver](#using-the-solver)
- [AI Usage Acknowledgment](#ai-usage-acknowledgment)

## Screenshots

All algorithms on the same map. Dijkstra can only follow the grid, while fast marching and fast sweeping
come close to the true distance and find a smooth path:

![Animated comparison of Dijkstra, fast marching and fast sweeping around disc obstacles](docs/images/comparison.gif)

Fast sweeping passes over the whole grid in alternating directions, until nothing changes any more:

![Animation of the sweeps around disc obstacles](docs/images/sweeping.gif)

A single algorithm, with the solve times of all of them:

![Fast marching of order 2 around disc obstacles](docs/images/single.png)

The front moves three times slower through the striped area, so the fastest path goes around it:

![Comparison of the algorithms on a map with a slow area](docs/images/slow_area.png)

The path follows the destination when it is moved:

![Moving the destination around a slow area](docs/images/destination.gif)

## Overview

This project solves the eikonal equation

```
|∇T(x)| = s(x),    T = 0 on the sources
```

on a regular grid and animates the solution. `T(x)` is the time at which a front that starts at the
sources first arrives at `x`, and the slowness `s(x)` is one over the local speed of the front.
Walls have infinite slowness.

| Method | Description | Error when the grid is refined |
| --- | --- | --- |
| Dijkstra | Shortest paths along the edges of the grid | Does not vanish, paths can only follow the grid |
| Fast marching, order 1 | Godunov upwind scheme | Shrinks like `h` |
| Fast marching, order 2 | The same with second-order differences | Shrinks like `h²` |
| Fast sweeping, order 1 | The equations of fast marching of order 1, solved by sweeping over the grid in alternating directions | Shrinks like `h` |

The orders hold for smooth solutions. Next to a point source the solution is not smooth, which makes
fast marching and fast sweeping less accurate there.

Fast sweeping gives the same result as fast marching of order 1, but does not need a heap. It repeats
its sweeps until one of them changes nothing. On open maps two to five sweeps are enough. Every time
the fastest paths change direction, around walls or through varying slowness, more sweeps are needed,
and fast marching becomes the faster method.

With locking, a sweep skips every node whose neighbours have not improved since its last update. This
changes neither the result nor the number of sweeps, but makes the later sweeps much cheaper.

The solver works in 1D, 2D and 3D. The visualizer shows 2D problems.

## Requirements

- [Odin](https://odin-lang.org) `dev-2026-12`
- raylib and raygui, which come with Odin on macOS and Windows

The [Odin installation page](https://odin-lang.org/docs/install/) explains how to install Odin on
Windows, macOS, Linux and the BSDs, including the compiler tools it needs on each platform.

Odin does not have a stable release yet, so other versions may fail to build the project. If yours
does, install [that exact release](https://github.com/odin-lang/Odin/releases/tag/dev-2026-12) or
use [Docker](#docker).

### Additional steps on Linux

Odin comes with raylib on Linux, but not with raygui, which has to be built from source and installed
as `libraygui.a`. The raylib that comes with Odin only supports X11. On a Wayland desktop it runs
through XWayland, which most desktops provide. For native Wayland support, raylib has to be built
from source as well.

The script [ci/install_toolchain.sh](ci/install_toolchain.sh) does both. It is written for Debian 13,
and installs the pinned versions of Odin, raylib and raygui. On other distributions, it shows the
necessary commands and packages.

## Build and Run

Build and start the visualizer from the root of the repository:

```sh
mkdir -p out
odin build . -o:speed -out:out/eikonal
./out/eikonal
```

On Windows, use `-out:out/eikonal.exe` and start `out\eikonal.exe`.

## Docker

The [Dockerfile](Dockerfile) uses the versions of Odin, raylib and raygui that are pinned in
[ci/install_toolchain.sh](ci/install_toolchain.sh). It supports `amd64` and `arm64`.

Build the project and run its tests, without installing Odin:

```sh
docker build --target build -t eikonal-build .
```

Run the tests again on the current state of the source code, without rebuilding the image:

```sh
docker run --rm -v "$PWD":/src eikonal-build odin test eikonal -out:/tmp/tests
```

On a Linux host, the visualizer can also run in a container. It supports Wayland and X11:

```sh
docker build -t eikonal .
```

With Wayland:

```sh
docker run --rm --device /dev/dri \
 -e XDG_SESSION_TYPE=wayland -e XDG_RUNTIME_DIR=/tmp -e WAYLAND_DISPLAY \
 -v "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY:/tmp/$WAYLAND_DISPLAY" \
 eikonal
```

With X11:

```sh
xhost +local:
docker run --rm --device /dev/dri \
 -e DISPLAY -v /tmp/.X11-unix:/tmp/.X11-unix \
 eikonal
xhost -local:
```

`xhost +local:` lets local programs of all users open windows, and the last command revokes this.

On macOS and Windows, use Docker for building and testing only, and run the visualizer natively.
Containers have no direct access to the screen there.

## Controls

| Input | Action |
| --- | --- |
| Left drag | Use the selected tool on the map |
| Right drag | Erase |
| `1` to `6` | Select an algorithm |
| `Tab` | Compare all algorithms side by side, or return to the selected one |
| `T` | Time all algorithms |
| `Space` | Run or pause |
| `N` | Accept a single node, or visit one with fast sweeping |
| `R` | Reset |
| `P` | Show or hide the path |
| `C` | Show or hide the contours |
| `F` | Show or hide the front |

The green marker `S` is the source and the red marker `D` is the destination. There can be several
sources, but only one destination. The white line is the fastest path between the destination and the
source that reaches it first. It appears as soon as the front arrives at the destination, and follows
when the destination is moved.

Fast sweeping has no front. The animation shows how each sweep improves the arrival times, and the
path appears at the end, because no value is final before that.

The front moves three times slower through areas with magenta stripes.

The comparison shows all algorithms on the same map. They accept the same number of nodes per frame,
or visit that many in the case of fast sweeping, and share one colour scale, so equal colours and contours mean equal arrival times. The caption
of each view shows the travel time and the length of its path. Drawing in one of the views changes all
of them.

The solve time next to each algorithm is measured in a separate run from start to finish, without
the drawing in between. It appears when the animation has finished, or for all algorithms after
pressing `T`. Changing the map clears the times. The status shows how long the animation itself took.

## Tests

```sh
odin test eikonal
```

The tests compare Dijkstra with exact grid distances, measure the order of convergence of fast
marching in 2D and 3D, compare fast sweeping with fast marching on random maps, and check paths, walls, invalid options, the heap and stepping.

## Continuous Integration

GitLab runs the pipeline in [.gitlab-ci.yml](.gitlab-ci.yml) for every push:

1. `test` runs all tests.
2. `build` builds the visualizer if the tests have passed. The program for Linux (`amd64`) can be
   downloaded from this job for four weeks. It needs a system at least as recent as Debian 13, and
   has to be made executable with `chmod +x eikonal` if the download has removed the permission.

Both jobs use the same pinned versions as the Dockerfile.

The GitHub mirror runs the same two jobs with [GitHub Actions](.github/workflows/ci.yml). The program
can be downloaded there from the summary page of the run.

## Project Structure

| File | Contents |
| --- | --- |
| `main.odin` | Entry point with the main loop |
| `ui/app.odin` | Application state and the procedures called by `main.odin` |
| `ui/problem.odin` | Maps and grid size |
| `ui/solve.odin` | Setting up, advancing and timing the solver |
| `ui/input.odin` | Keyboard, mouse and painting |
| `ui/view.odin` | Drawing of the map, contours, path and markers |
| `ui/panel.odin` | Control panel |
| `ui/fonts/` | Fira Sans, under the [SIL Open Font License](ui/fonts/OFL.txt) |
| `eikonal/solver.odin` | Solver state, options and the procedures shared by all methods |
| `eikonal/dijkstra.odin` | Dijkstra's algorithm |
| `eikonal/fmm.odin` | Fast marching method |
| `eikonal/fsm.odin` | Fast sweeping method |
| `eikonal/path.odin` | Reconstruction of the fastest path |
| `eikonal/grid.odin` | Grid and index calculations |
| `eikonal/heap.odin` | Binary min-heap with decrease-key |
| `eikonal/utils.odin` | Shared helpers |
| `eikonal/*_test.odin` | Tests |
| `docs/images/` | Images for this README |
| `ci/install_toolchain.sh` | Installs the pinned versions of Odin, raylib and raygui on Debian |

## Using the Solver

```odin
package main

import "core:fmt"
import "core:slice"
import "eikonal"

main :: proc() {
   grid, grid_err := eikonal.make_grid({101, 101}, {0.01, 0.01})
   assert(grid_err == .None)

   slowness := make([]f64, grid.count)
   defer delete(slowness)
   slice.fill(slowness, 1)

   // sources have a finite arrival time, all other nodes start at infinity
   arrival_time := make([]f64, grid.count)
   defer delete(arrival_time)
   slice.fill(arrival_time, eikonal.INF)
   arrival_time[eikonal.index_of(&grid, {50, 50, 0})] = 0

   // the solver works on its own copy of slowness and arrival_time
   solver, err := eikonal.solver_init(
      grid,
      .Fast_Marching,
      {connectivity = .Face_Connectivity, max_iterations = uint(grid.count) + 1, order = 2},
      slowness,
      arrival_time,
   )
   assert(err == .None)
   defer eikonal.solver_destroy(&solver)

   err = eikonal.solver_run(&solver)
   assert(err == .None)
   fmt.println(solver.nodes[eikonal.index_of(&grid, {50, 100, 0})].arrival_time) // about 0.5
}
```

| Option | Meaning |
| --- | --- |
| `connectivity` | Neighbours used by Dijkstra: `Face` (4 in 2D, 6 in 3D), `Edge` (8 and 18) or `Vertex` (26, 3D only). Fast marching and fast sweeping need `Face_Connectivity`. |
| `max_iterations` | Limit on the number of accepted nodes, or of visited nodes for fast sweeping, where every sweep visits all nodes. If it is reached, the solver stops with `converged = false`. |
| `order` | Order of fast marching, 1 or 2. Must be 1 for fast sweeping. Ignored by Dijkstra. |
| `locking` | Fast sweeping only: skip nodes that cannot have changed. Off by default. |

Use `solver_step` instead of `solver_run` to advance the solver by a few nodes at a time.

`solver_path` returns the fastest path from a node back to its source. Dijkstra follows the stored
predecessors, while the other two follow the steepest descent of the arrival time:

```odin
path, ok := eikonal.solver_path(&solver, eikonal.index_of(&grid, {50, 100, 0}))
defer delete(path)
```

## AI Usage Acknowledgment

In this project Anthropic's Opus 5.6 model was used to make the UI look clean, writting tests and making sure the ci/cd works properly.
