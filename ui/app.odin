package ui

import "core:c"
import "../eikonal"
import rl "vendor:raylib"

MARGIN :: 24
VIEW_SIZE :: 780
PANEL_X :: MARGIN + VIEW_SIZE + MARGIN
PANEL_WIDTH :: 380
WINDOW_WIDTH :: PANEL_X + PANEL_WIDTH + MARGIN
WINDOW_HEIGHT :: VIEW_SIZE + 2 * MARGIN

INF :: eikonal.INF
SLOW_MEDIUM :: 3.0 // slowness painted by the Slow brush, open space has slowness 1

BACKGROUND :: rl.Color{24, 25, 31, 255}
SOURCE_COLOR :: rl.Color{38, 166, 91, 255}
DESTINATION_COLOR :: rl.Color{226, 54, 70, 255}

RESOLUTIONS := [?]int{50, 100, 200}

Algorithm :: enum {
	Dijkstra_4,
	Dijkstra_8,
	FMM_1,
	FMM_2,
	FSM,
	FSM_Locking,
}

ALGORITHM_NAMES := [Algorithm]cstring {
	.Dijkstra_4  = "Dijkstra, 4 neighbours",
	.Dijkstra_8  = "Dijkstra, 8 neighbours",
	.FMM_1       = "Fast marching, order 1",
	.FMM_2       = "Fast marching, order 2",
	.FSM         = "Fast sweeping, order 1",
	.FSM_Locking = "Fast sweeping, locking",
}

// The order of these enums matches the labels of their toggle groups.
Scene :: enum c.int {
	Open,
	Slit,
	Discs,
	Lens,
}

Tool :: enum c.int {
	Source,
	Destination,
	Wall,
	Slow,
	Erase,
}

// The state of one algorithm on the current map.
Run :: struct {
	solver:   eikonal.Solver,
	path:     []eikonal.Point, // from the destination to a source, nil if not reached
	max_time: f64, // largest arrival time of the finished solve
	// Milliseconds for a complete solve without drawing, shown once the animation is done.
	measured: f64,
	texture:  rl.Texture2D, // one pixel per node
}

App :: struct {
	// problem, owned by the app; the solvers work on copies
	n:             int, // nodes per side of the unit square
	slowness:      []f64,
	source:        []bool,
	destination:   int,

	// Only the selected algorithm is kept up to date, or all of them while comparing.
	algorithm:     Algorithm,
	compare:       bool,
	runs:          [Algorithm]Run,
	timings:       [Algorithm]Maybe(f64),
	elapsed:       f64, // seconds the current animation has been running

	// controls
	resolution:    c.int,
	scene:         c.int,
	tool:          c.int,
	brush_radius:  f32, // in nodes
	speed:         f32, // 0..1, see steps_per_frame
	running:       bool,
	show_contours: bool,
	show_front:    bool,
	show_path:     bool,
	painting:      bool, // the current drag started inside a view
	painted_view:  Algorithm, // the view it started in
	last_cell:     [2]int,

	// rendering
	pixels:        []rl.Color, // buffer for updating the textures
	font:          rl.Font,
}

// Create the window and load the first scene.
init :: proc() -> (app: App) {
	rl.SetConfigFlags({.MSAA_4X_HINT, .VSYNC_HINT, .WINDOW_HIGHDPI})
	rl.InitWindow(WINDOW_WIDTH, WINDOW_HEIGHT, "Eikonal visualizer")
	rl.SetTargetFPS(60)

	app = App {
		algorithm     = .FMM_1,
		scene         = c.int(Scene.Slit),
		resolution    = 1,
		tool          = c.int(Tool.Wall),
		brush_radius  = 2,
		speed         = 0.5,
		show_contours = true,
		show_front    = true,
		show_path     = true,
	}
	app.font = load_font()
	setup_style(app.font)
	set_resolution(&app)
	return
}

should_close :: proc() -> bool {
	return rl.WindowShouldClose()
}

// Handle input and advance the solver by one frame.
update :: proc(app: ^App) {
	handle_keys(app)
	handle_painting(app)
	if app.running {
		app.elapsed += f64(rl.GetFrameTime())
		step(app, steps_per_frame(app))
	}
}

draw :: proc(app: ^App) {
	for algorithm in Algorithm {
		if is_active(app, algorithm) do update_texture(app, &app.runs[algorithm])
	}

	rl.BeginDrawing()
	rl.ClearBackground(BACKGROUND)
	draw_views(app)
	draw_panel(app)
	rl.EndDrawing()

	free_all(context.temp_allocator)
}

// Free everything and close the window.
destroy :: proc(app: ^App) {
	free_problem(app)
	rl.UnloadFont(app.font)
	rl.CloseWindow()
}
