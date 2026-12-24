package ui

import "core:c"
import "core:fmt"
import rl "vendor:raylib"

TEXT_SIZE :: 18
TEXT_COLOR :: rl.Color{222, 224, 232, 255}
MUTED_COLOR :: rl.Color{146, 150, 168, 255}
GAP :: 6
ROW :: 32

FONT_DATA := #load("fonts/FiraSans-Regular.ttf")

load_font :: proc() -> rl.Font {
	font := rl.LoadFontFromMemory(".ttf", raw_data(FONT_DATA), c.int(len(FONT_DATA)), 48, nil, 0)
	rl.GenTextureMipmaps(&font.texture)
	rl.SetTextureFilter(font.texture, .TRILINEAR)
	return font
}

setup_style :: proc(font: rl.Font) {
	set :: proc(property: rl.GuiControlProperty, color: u32) {
		rl.GuiSetStyle(.DEFAULT, c.int(property), cast(c.int)color)
	}
	rl.GuiSetFont(font)
	rl.GuiSetStyle(.DEFAULT, c.int(rl.GuiDefaultProperty.TEXT_SIZE), TEXT_SIZE)
	rl.GuiSetStyle(.DEFAULT, c.int(rl.GuiDefaultProperty.TEXT_SPACING), 0)
	rl.GuiSetStyle(.TOGGLE, c.int(rl.GuiToggleProperty.GROUP_PADDING), GAP)
	set(.BORDER_COLOR_NORMAL, 0x454a5eff)
	set(.BASE_COLOR_NORMAL, 0x2b2e3aff)
	set(.TEXT_COLOR_NORMAL, 0xdee0e8ff)
	set(.BORDER_COLOR_FOCUSED, 0x7f9cf0ff)
	set(.BASE_COLOR_FOCUSED, 0x363b4cff)
	set(.TEXT_COLOR_FOCUSED, 0xffffffff)
	set(.BORDER_COLOR_PRESSED, 0x7f9cf0ff)
	set(.BASE_COLOR_PRESSED, 0x3f5bb5ff)
	set(.TEXT_COLOR_PRESSED, 0xffffffff)
}

// Panel layout: every element is drawn at y and moves it down.
Panel :: struct {
	font: rl.Font,
	y:    f32,
}

text :: proc(p: ^Panel, label: cstring, x, y: f32, color := TEXT_COLOR) {
	rl.DrawTextEx(p.font, label, {x, y}, TEXT_SIZE, 0, color)
}

text_right :: proc(p: ^Panel, label: cstring, right, y: f32, color := TEXT_COLOR) {
	width := rl.MeasureTextEx(p.font, label, TEXT_SIZE, 0).x
	text(p, label, right - width, y, color)
}

heading :: proc(p: ^Panel, label: cstring) {
	p.y += 10
	text(p, label, PANEL_X, p.y, MUTED_COLOR)
	p.y += 24
}

// A label on the left and its value on the right.
field :: proc(p: ^Panel, label, value: cstring) {
	text(p, label, PANEL_X, p.y)
	text_right(p, value, PANEL_X + PANEL_WIDTH, p.y)
	p.y += 23
}

// A row of mutually exclusive buttons. Returns true if the selection changed.
choice :: proc(p: ^Panel, labels: cstring, count: int, active: ^c.int) -> bool {
	before := active^
	width := (PANEL_WIDTH - GAP * f32(count - 1)) / f32(count)
	rl.GuiToggleGroup({PANEL_X, p.y, width, ROW}, labels, active)
	p.y += ROW + GAP
	return active^ != before
}

button :: proc(p: ^Panel, column, count: int, label: cstring) -> bool {
	width := (PANEL_WIDTH - GAP * f32(count - 1)) / f32(count)
	return rl.GuiButton({PANEL_X + f32(column) * (width + GAP), p.y, width, ROW}, label)
}

slider :: proc(p: ^Panel, label, value: cstring, v: ^f32, low, high: f32) {
	text(p, label, PANEL_X, p.y + 2)
	rl.GuiSliderBar({PANEL_X + 130, p.y, PANEL_WIDTH - 190, 24}, "", "", v, low, high)
	text_right(p, value, PANEL_X + PANEL_WIDTH, p.y + 2)
	p.y += 24 + GAP
}

// One row per algorithm with its name and solve time. Clicking a row selects it.
algorithm_table :: proc(p: ^Panel, app: ^App) {
	HEIGHT :: 26
	rl.GuiSetStyle(.TOGGLE, c.int(rl.GuiControlProperty.TEXT_ALIGNMENT), c.int(rl.GuiTextAlignment.TEXT_ALIGN_LEFT))
	rl.GuiSetStyle(.TOGGLE, c.int(rl.GuiControlProperty.TEXT_PADDING), 10)
	defer {
		rl.GuiSetStyle(.TOGGLE, c.int(rl.GuiControlProperty.TEXT_ALIGNMENT), c.int(rl.GuiTextAlignment.TEXT_ALIGN_CENTER))
		rl.GuiSetStyle(.TOGGLE, c.int(rl.GuiControlProperty.TEXT_PADDING), 0)
	}

	for algorithm in Algorithm {
		selected := algorithm == app.algorithm
		rl.GuiToggle({PANEL_X, p.y, PANEL_WIDTH, HEIGHT}, ALGORITHM_NAMES[algorithm], &selected)
		if selected do select_algorithm(app, algorithm)

		value: cstring = "not run"
		milliseconds, timed := app.timings[algorithm].?
		if timed do value = fmt.ctprintf("%.2f ms", milliseconds)
		text_right(p, value, PANEL_X + PANEL_WIDTH - 10, p.y + 4, timed ? TEXT_COLOR : MUTED_COLOR)
		p.y += HEIGHT + 4
	}
}

// Like choice, but with buttons as wide as their labels need.
tool_choice :: proc(p: ^Panel, app: ^App) {
	names := [Tool]cstring {
		.Source      = "Source",
		.Destination = "Destination",
		.Wall        = "Wall",
		.Slow        = "Slow",
		.Erase       = "Erase",
	}
	labels: f32
	for name in names do labels += rl.MeasureTextEx(p.font, name, TEXT_SIZE, 0).x
	padding := (PANEL_WIDTH - GAP * f32(len(Tool) - 1) - labels) / len(Tool)

	x := f32(PANEL_X)
	for name, tool in names {
		width := rl.MeasureTextEx(p.font, name, TEXT_SIZE, 0).x + padding
		selected := app.tool == c.int(tool)
		rl.GuiToggle({x, p.y, width, ROW}, name, &selected)
		if selected do app.tool = c.int(tool)
		x += width + GAP
	}
	p.y += ROW + GAP
}

draw_panel :: proc(app: ^App) {
	p := &Panel{font = app.font, y = MARGIN - 10}

	heading(p, "Algorithm")
	text_right(p, "Solve time", PANEL_X + PANEL_WIDTH - 10, p.y - 24, MUTED_COLOR)
	algorithm_table(p, app)
	if button(p, 0, 2, "Time all") do time_all(app)
	if button(p, 1, 2, app.compare ? "Show selected" : "Compare all") do toggle_compare(app)
	p.y += ROW

	heading(p, "Animation")
	if button(p, 0, 3, app.running ? "Pause" : "Run") do toggle_running(app)
	if button(p, 1, 3, "Step") {
		app.running = false
		step(app, 1)
	}
	if button(p, 2, 3, "Reset") {
		app.running = false
		reset(app)
	}
	p.y += ROW + GAP
	slider(p, "Nodes per frame", fmt.ctprintf("%d", steps_per_frame(app)), &app.speed, 0, 1)

	heading(p, "Map")
	if choice(p, "Open;Slit;Discs;Lens", len(Scene), &app.scene) do load_scene(app)
	if choice(p, "50 x 50;100 x 100;200 x 200", len(RESOLUTIONS), &app.resolution) {
		set_resolution(app)
	}

	heading(p, "Draw on the map")
	tool_choice(p, app)
	slider(p, "Brush radius", fmt.ctprintf("%.1f", app.brush_radius), &app.brush_radius, 0, 10)

	heading(p, "Show")
	rl.GuiCheckBox({PANEL_X, p.y, 20, 20}, "Path", &app.show_path)
	rl.GuiCheckBox({PANEL_X + 120, p.y, 20, 20}, "Contours", &app.show_contours)
	rl.GuiCheckBox({PANEL_X + 270, p.y, 20, 20}, "Front", &app.show_front)
	p.y += 20 + GAP

	heading(p, "Status")
	status: cstring = is_finished(app) ? "Finished" : app.running ? "Running" : "Paused"
	field(p, status, fmt.ctprintf("%.1f s", app.elapsed))
	view, inside := hovered_view(app)
	if !app.compare do draw_path_status(p, app, &app.runs[app.algorithm])
	if inside do draw_node_status(p, app, &app.runs[view], mouse_cell(app, view))

	bottom := f32(MARGIN + VIEW_SIZE - 44)
	text(p, "Tab: compare     Left drag: draw     Right drag: erase", PANEL_X, bottom, MUTED_COLOR)
	text(p, "Space: run     N: step     R: reset     T: time all", PANEL_X, bottom + 23, MUTED_COLOR)
}

draw_path_status :: proc(p: ^Panel, app: ^App, run: ^Run) {
	if run.solver.method == .Fast_Sweeping {
		sweep := fmt.ctprintf("%d, sweep %d", run.solver.iterations, run.solver.sweep + 1)
		field(p, "Nodes visited", sweep)
	} else {
		field(p, "Nodes accepted", fmt.ctprintf("%d", run.solver.iterations))
	}
	if run.path != nil {
		t := run.solver.nodes[app.destination].arrival_time
		length := path_length(run.path, app.n)
		field(p, "Path", fmt.ctprintf("time %.4f, length %.4f", t, length))
	} else {
		field(p, "Path", missing_path(app, run))
	}
}

draw_node_status :: proc(p: ^Panel, app: ^App, run: ^Run, cell: [2]int) {
	i := cell.y * app.n + cell.x
	t := run.solver.nodes[i].arrival_time
	value: cstring = "not reached yet"
	if app.slowness[i] >= INF {
		value = "wall"
	} else if t < INF {
		value = fmt.ctprintf("time %.4f", t)
	}
	field(p, fmt.ctprintf("Node (%d, %d)", cell.x, cell.y), value)
}
