package ui

import "core:c"
import "core:math"
import "core:slice"
import rl "vendor:raylib"
import "../eikonal"

// Reallocate everything that depends on the resolution and reload the scene.
set_resolution :: proc(app: ^App) {
	free_problem(app)
	app.n = RESOLUTIONS[app.resolution]
	count := app.n * app.n
	app.slowness = make([]f64, count)
	app.source = make([]bool, count)
	app.pixels = make([]rl.Color, count)

	image := rl.GenImageColor(c.int(app.n), c.int(app.n), rl.BLACK)
	for &run in app.runs {
		run.texture = rl.LoadTextureFromImage(image)
		rl.SetTextureFilter(run.texture, .POINT)
	}
	rl.UnloadImage(image)

	load_scene(app)
}

// Free everything that depends on the resolution.
free_problem :: proc(app: ^App) {
	for &run in app.runs {
		eikonal.solver_destroy(&run.solver)
		delete(run.path)
		if run.texture.id != 0 do rl.UnloadTexture(run.texture)
		run = {}
	}
	delete(app.slowness)
	delete(app.source)
	delete(app.pixels)
	app.slowness, app.source, app.pixels = nil, nil, nil
}

load_scene :: proc(app: ^App) {
	DISCS := [?][3]f64 { 	// x, y, radius
		{0.32, 0.25, 0.10},
		{0.62, 0.18, 0.09},
		{0.45, 0.52, 0.12},
		{0.80, 0.45, 0.11},
		{0.22, 0.72, 0.11},
		{0.62, 0.80, 0.10},
	}

	slice.fill(app.slowness, 1)
	slice.fill(app.source, false)

	scene := Scene(app.scene)
	source, destination: [2]f64
	switch scene {
	case .Open:
		source, destination = {0.2, 0.3}, {0.85, 0.7}
	case .Slit:
		source, destination = {0.15, 0.2}, {0.85, 0.25}
	case .Discs:
		source, destination = {0.07, 0.07}, {0.93, 0.93}
	case .Lens:
		source, destination = {0.1, 0.45}, {0.9, 0.55}
	}

	for &s, i in app.slowness {
		x := f64(i % app.n) / f64(app.n - 1)
		y := f64(i / app.n) / f64(app.n - 1)
		switch scene {
		case .Open:
		case .Slit:
			if abs(x - 0.5) < 0.02 && abs(y - 0.5) > 0.05 do s = INF
		case .Discs:
			for disc in DISCS {
				if math.hypot(x - disc.x, y - disc.y) < disc.z do s = INF
			}
		case .Lens:
			if math.hypot(x - 0.5, y - 0.5) < 0.2 do s = SLOW_MEDIUM
		}
	}
	app.source[node_at(app, source)] = true
	app.destination = node_at(app, destination)
	problem_changed(app)
}

// The node closest to a position in the unit square.
node_at :: proc(app: ^App, p: [2]f64) -> int {
	column := int(math.round(p.x * f64(app.n - 1)))
	row := int(math.round(p.y * f64(app.n - 1)))
	return row * app.n + column
}
