package ui

import "core:fmt"
import "core:math"
import "../eikonal"
import rl "vendor:raylib"

CAPTION :: 46 // height of the two-line caption above a view
CONTOUR_COUNT :: 20
WALL_COLOR :: rl.Color{12, 12, 16, 255}
FRONT_COLOR :: rl.Color{255, 140, 40, 255}
// magenta does not occur in viridis, so slow areas stand out from every arrival time
SLOW_COLOR :: rl.Color{255, 92, 205, 255}

// Polynomial approximation of the viridis colour map.
viridis :: proc(t: f64) -> rl.Color {
	COEFFICIENTS := [7][3]f64 {
		{0.2777273272, 0.0054073445, 0.3340998053},
		{0.1050930431, 1.4046135299, 1.3845901626},
		{-0.3308618287, 0.2148475595, 0.0950951630},
		{-4.6342304990, -5.7991009734, -19.3324409563},
		{6.2282699363, 14.1799333668, 56.6905526007},
		{4.7763849977, -13.7451453777, -65.3530326334},
		{-5.4354558559, 4.6458526122, 26.3124352496},
	}
	x := clamp(t, 0, 1)
	v: [3]f64
	#reverse for k in COEFFICIENTS do v = v * x + k
	return {
		u8(clamp(v.r, 0, 1) * 255),
		u8(clamp(v.g, 0, 1) * 255),
		u8(clamp(v.b, 0, 1) * 255),
		255,
	}
}

update_texture :: proc(app: ^App, run: ^Run) {
	scale := max_time(app)
	// while sweeping, all reached nodes are candidates
	has_front := app.show_front && run.solver.method != .Fast_Sweeping
	for &pixel, i in app.pixels {
		t := run.solver.nodes[i].arrival_time
		switch {
		case app.slowness[i] >= INF:
			pixel = WALL_COLOR
		case has_front && run.solver.nodes[i].state == .Candidate:
			pixel = FRONT_COLOR
		case t >= INF:
			pixel = {70, 73, 86, 255}
		case:
			pixel = viridis(t / scale)
		}
	}
	rl.UpdateTexture(run.texture, raw_data(app.pixels))
}

// A single view fills the whole area. While comparing, there are two rows of up to
// three views with a caption above each of them.
view_rectangle :: proc(app: ^App, algorithm: Algorithm) -> rl.Rectangle {
	if !app.compare do return {MARGIN, MARGIN, VIEW_SIZE, VIEW_SIZE}
	COLUMNS :: 3
	SPACE :: 15
	SMALL :: (VIEW_SIZE - (COLUMNS - 1) * SPACE) / COLUMNS
	column, row := f32(int(algorithm) % COLUMNS), f32(int(algorithm) / COLUMNS)
	return {
		MARGIN + column * (SMALL + SPACE),
		MARGIN + CAPTION + row * (SMALL + CAPTION + 2 * SPACE),
		SMALL,
		SMALL,
	}
}

// Screen position of a point given as (row, column).
screen_position :: proc(app: ^App, view: rl.Rectangle, row, column: f64) -> rl.Vector2 {
	size := f64(view.width) / f64(app.n)
	return {view.x + f32((column + 0.5) * size), view.y + f32((row + 0.5) * size)}
}

draw_views :: proc(app: ^App) {
	for &run, algorithm in app.runs {
		if !is_active(app, algorithm) do continue
		view := view_rectangle(app, algorithm)
		draw_view(app, &run, view)
		if app.compare do draw_caption(app, &run, algorithm, view)
	}
}

draw_view :: proc(app: ^App, run: ^Run, view: rl.Rectangle) {
	n := f32(app.n)
	rl.DrawTexturePro(run.texture, {0, 0, n, n}, view, {}, 0, rl.WHITE)
	draw_slow_areas(app, view)
	if app.show_contours do draw_contours(app, run, view)
	if app.show_path do draw_path(app, run, view)

	for is_source, i in app.source {
		if is_source do draw_marker(app, view, i, "S", SOURCE_COLOR)
	}
	draw_marker(app, view, app.destination, "D", DESTINATION_COLOR)

	// shown at the same node in all views
	if hovered, inside := hovered_view(app); inside {
		cell := mouse_cell(app, hovered)
		center := screen_position(app, view, f64(cell.y), f64(cell.x))
		radius := (tool_radius(app, Tool(app.tool)) + 0.5) * view.width / n
		rl.DrawCircleLinesV(center, radius, {255, 255, 255, 180})
	}
}

// Name of the algorithm with the travel time and length of its path. The selected one is highlighted.
draw_caption :: proc(app: ^App, run: ^Run, algorithm: Algorithm, view: rl.Rectangle) {
	selected := algorithm == app.algorithm
	y := view.y - CAPTION
	color := selected ? rl.WHITE : MUTED_COLOR
	rl.DrawTextEx(app.font, ALGORITHM_NAMES[algorithm], {view.x, y}, TEXT_SIZE, 0, color)

	value := missing_path(app, run)
	if run.path != nil {
		t := run.solver.nodes[app.destination].arrival_time
		value = fmt.ctprintf("time %.4f, length %.4f", t, path_length(run.path, app.n))
	}
	rl.DrawTextEx(app.font, value, {view.x, y + 21}, TEXT_SIZE, 0, color)

	if selected {
		outline := rl.Rectangle{view.x - 3, view.y - 3, view.width + 6, view.height + 6}
		rl.DrawRectangleLinesEx(outline, 3, {127, 156, 240, 255})
	}
}

// Why there is no path from the destination.
missing_path :: proc(app: ^App, run: ^Run) -> cstring {
	switch {
	case run.solver.done:
		return "unreachable"
	case run.solver.nodes[app.destination].state == .Candidate:
		return "not final yet"
	}
	return "not reached yet"
}

// Lines and markers shrink with the view, but stay large enough to be seen.
view_scale :: proc(view: rl.Rectangle) -> f32 {
	return max(view.width / VIEW_SIZE, 0.7)
}

is_slow :: proc(app: ^App, row, column: int) -> bool {
	if row < 0 || row >= app.n || column < 0 || column >= app.n do return false
	slowness := app.slowness[row * app.n + column]
	return slowness > 1 && slowness < INF
}

// Diagonal stripes and an outline.
draw_slow_areas :: proc(app: ^App, view: rl.Rectangle) {
	STRIPE_DISTANCE :: 14 // horizontal distance in pixels
	size := view.width / f32(app.n)
	for row in 0 ..< app.n {
		for column in 0 ..< app.n {
			if !is_slow(app, row, column) do continue
			x0, y0 := view.x + f32(column) * size, view.y + f32(row) * size
			x1, y1 := x0 + size, y0 + size

			// The stripes are the lines x + y = k * STRIPE_DISTANCE, cut off at the edges
			// of the node. That way they continue in the next one.
			for k := math.ceil((x0 + y0) / STRIPE_DISTANCE);
			    k * STRIPE_DISTANCE < x1 + y1;
			    k += 1 {
				sum := k * STRIPE_DISTANCE
				left, right := max(x0, sum - y1), min(x1, sum - y0)
				rl.DrawLineEx({left, sum - left}, {right, sum - right}, 2, rl.Fade(SLOW_COLOR, 0.55))
			}

			if !is_slow(app, row - 1, column) do rl.DrawLineEx({x0, y0}, {x1, y0}, 3, SLOW_COLOR)
			if !is_slow(app, row + 1, column) do rl.DrawLineEx({x0, y1}, {x1, y1}, 3, SLOW_COLOR)
			if !is_slow(app, row, column - 1) do rl.DrawLineEx({x0, y0}, {x0, y1}, 3, SLOW_COLOR)
			if !is_slow(app, row, column + 1) do rl.DrawLineEx({x1, y0}, {x1, y1}, 3, SLOW_COLOR)
		}
	}
}

draw_marker :: proc(
	app: ^App,
	view: rl.Rectangle,
	node: int,
	label: cstring,
	color: rl.Color,
) {
	scale := view_scale(view)
	font_size := 18 * scale
	center := screen_position(app, view, f64(node / app.n), f64(node % app.n))
	rl.DrawCircleV(center, 14 * scale, rl.WHITE)
	rl.DrawCircleV(center, 12 * scale, color)
	size := rl.MeasureTextEx(app.font, label, font_size, 0)
	rl.DrawTextEx(app.font, label, center - size / 2, font_size, 0, rl.WHITE)
}

// White line with a dark outline, so that it stands out from every colour below it.
draw_path :: proc(app: ^App, run: ^Run, view: rl.Rectangle) {
	for pass in 0 ..< 2 {
		width := (pass == 0 ? 8 : 4) * view_scale(view)
		color := pass == 0 ? rl.Color{0, 0, 0, 200} : rl.WHITE
		previous: rl.Vector2
		for p, i in run.path {
			position := screen_position(app, view, p[0], p[1])
			if i > 0 do rl.DrawLineEx(previous, position, width, color)
			rl.DrawCircleV(position, width / 2, color) // round joints
			previous = position
		}
	}
}

// Marching squares: in every square of four nodes, connect the points on its edges
// where the arrival time crosses a contour level.
draw_contours :: proc(app: ^App, run: ^Run, view: rl.Rectangle) {
	CORNERS :: [4][2]int{{0, 0}, {0, 1}, {1, 1}, {1, 0}} // row, column
	corners := CORNERS
	spacing := max_time(app) / CONTOUR_COUNT

	for row in 0 ..< app.n - 1 {
		for column in 0 ..< app.n - 1 {
			times: [4]f64
			low, high := INF, 0.0
			for corner, k in corners {
				t := run.solver.nodes[(row + corner[0]) * app.n + column + corner[1]].arrival_time
				times[k] = t
				low, high = min(low, t), max(high, t)
			}
			if high >= INF do continue

			for level := math.floor(low / spacing) + 1; level * spacing <= high; level += 1 {
				t := level * spacing
				crossings: [4]rl.Vector2
				count := 0
				for k in 0 ..< 4 {
					a, b := times[k], times[(k + 1) % 4]
					if (a < t) == (b < t) do continue
					from, to := corners[k], corners[(k + 1) % 4]
					f := (t - a) / (b - a)
					crossings[count] = screen_position(
						app,
						view,
						f64(row) + f64(from[0]) + f * f64(to[0] - from[0]),
						f64(column) + f64(from[1]) + f * f64(to[1] - from[1]),
					)
					count += 1
				}
				for k := 0; k + 1 < count; k += 2 {
					rl.DrawLineEx(crossings[k], crossings[k + 1], 1.5, {255, 255, 255, 110})
				}
			}
		}
	}
}

// Length of the path in the unit square.
path_length :: proc(path: []eikonal.Point, n: int) -> (length: f64) {
	for i in 1 ..< len(path) {
		delta := path[i] - path[i - 1]
		length += math.hypot(delta[0], delta[1])
	}
	return length / f64(n - 1)
}
