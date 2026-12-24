package ui

import "core:math"
import rl "vendor:raylib"

handle_keys :: proc(app: ^App) {
	#partial switch rl.GetKeyPressed() {
	case .SPACE:
		toggle_running(app)
	case .N:
		app.running = false
		step(app, 1)
	case .R:
		app.running = false
		reset(app)
	case .TAB:
		toggle_compare(app)
	case .T:
		time_all(app)
	case .ONE:
		select_algorithm(app, .Dijkstra_4)
	case .TWO:
		select_algorithm(app, .Dijkstra_8)
	case .THREE:
		select_algorithm(app, .FMM_1)
	case .FOUR:
		select_algorithm(app, .FMM_2)
	case .FIVE:
		select_algorithm(app, .FSM)
	case .SIX:
		select_algorithm(app, .FSM_Locking)
	case .P:
		app.show_path = !app.show_path
	case .C:
		app.show_contours = !app.show_contours
	case .F:
		app.show_front = !app.show_front
	}
}

// The view under the mouse, identified by its algorithm.
hovered_view :: proc(app: ^App) -> (view: Algorithm, inside: bool) {
	for algorithm in Algorithm {
		if !is_active(app, algorithm) do continue
		if rl.CheckCollisionPointRec(rl.GetMousePosition(), view_rectangle(app, algorithm)) {
			return algorithm, true
		}
	}
	return app.algorithm, false
}

// Column and row of the node under the mouse; clamped to the grid when outside the view.
mouse_cell :: proc(app: ^App, view: Algorithm) -> (cell: [2]int) {
	rectangle := view_rectangle(app, view)
	position := rl.GetMousePosition() - {rectangle.x, rectangle.y}
	size := rectangle.width / f32(app.n)
	cell.x = clamp(int(position.x / size), 0, app.n - 1)
	cell.y = clamp(int(position.y / size), 0, app.n - 1)
	return
}

// Left button uses the selected tool, right button erases.
handle_painting :: proc(app: ^App) {
	left, right := rl.IsMouseButtonDown(.LEFT), rl.IsMouseButtonDown(.RIGHT)
	if !left && !right {
		app.painting = false
		return
	}

	view, inside := hovered_view(app)
	if app.painting do view = app.painted_view // do not jump to another view
	cell := mouse_cell(app, view)
	if !app.painting {
		pressed := rl.IsMouseButtonPressed(.LEFT) || rl.IsMouseButtonPressed(.RIGHT)
		if !inside || !pressed do return
		app.painting = true
		app.painted_view = view
		app.last_cell = cell
	} else if cell == app.last_cell {
		return
	}
	defer app.last_cell = cell

	tool := right ? Tool.Erase : Tool(app.tool)
	if tool == .Destination {
		move_destination(app, cell)
		return
	}

	// fill the gap to the previous cell, so that fast strokes stay connected
	delta := cell - app.last_cell
	count := max(abs(delta.x), abs(delta.y), 1)
	for i in 0 ..= count {
		paint(app, app.last_cell + delta * i / count, tool)
	}
	problem_changed(app)
}

// The arrival times do not depend on the destination, so only the path changes.
move_destination :: proc(app: ^App, cell: [2]int) {
	node := cell.y * app.n + cell.x
	if app.slowness[node] >= INF do return
	app.destination = node
	for &run, algorithm in app.runs {
		if is_active(app, algorithm) do update_path(app, &run)
	}
}

// Radius of the selected tool in nodes. Sources and the destination are single nodes.
tool_radius :: proc(app: ^App, tool: Tool) -> f32 {
	return tool == .Source || tool == .Destination ? 0 : app.brush_radius
}

paint :: proc(app: ^App, center: [2]int, tool: Tool) {
	radius := f64(tool_radius(app, tool))
	r := int(math.ceil(radius))
	for y in max(center.y - r, 0) ..= min(center.y + r, app.n - 1) {
		for x in max(center.x - r, 0) ..= min(center.x + r, app.n - 1) {
			if math.hypot(f64(x - center.x), f64(y - center.y)) > radius do continue
			i := y * app.n + x
			switch tool {
			case .Source:
				app.source[i] = true
				if app.slowness[i] >= INF do app.slowness[i] = 1
			case .Wall:
				// walls never cover a source or the destination
				if !app.source[i] && i != app.destination do app.slowness[i] = INF
			case .Slow:
				app.slowness[i] = SLOW_MEDIUM
			case .Erase:
				app.source[i] = false
				app.slowness[i] = 1
			case .Destination:
			}
		}
	}
}
