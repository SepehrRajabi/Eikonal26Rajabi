package ui

import "core:fmt"
import "core:math"
import "core:time"
import "../eikonal"

make_solver :: proc(app: ^App, algorithm: Algorithm) -> eikonal.Solver {
	h := 1 / f64(app.n - 1)
	grid, grid_err := eikonal.make_grid({app.n, app.n}, {h, h})
	fmt.assertf(grid_err == .None, "make_grid failed: %v", grid_err)

	method := eikonal.Method.Fast_Marching
	options := eikonal.Options {
		connectivity   = .Face_Connectivity,
		max_iterations = uint(grid.count) + 1,
		order          = 1,
	}
	switch algorithm {
	case .Dijkstra_4:
		method = .Dijkstra
	case .Dijkstra_8:
		method = .Dijkstra
		options.connectivity = .Edge_Connectivity
	case .FMM_1:
	case .FMM_2:
		options.order = 2
	case .FSM, .FSM_Locking:
		method = .Fast_Sweeping
		options.locking = algorithm == .FSM_Locking
		options.max_iterations = max(uint) // every sweep visits all nodes
	}

	arrival_time := make([]f64, grid.count)
	defer delete(arrival_time)
	for &t, i in arrival_time do t = app.source[i] ? 0 : INF

	solver, err := eikonal.solver_init(grid, method, options, app.slowness, arrival_time)
	fmt.assertf(err == .None, "solver_init failed: %v", err)
	return solver
}

// Solve from start to finish without interruption. Only the algorithm itself is timed,
// not the setup of its arrays.
timed_solve :: proc(
	app: ^App,
	algorithm: Algorithm,
) -> (
	solver: eikonal.Solver,
	milliseconds: f64,
) {
	solver = make_solver(app, algorithm)
	start := time.tick_now()
	err := eikonal.solver_run(&solver)
	milliseconds = time.duration_milliseconds(time.tick_since(start))
	fmt.assertf(err == .None, "solver_run failed: %v", err)
	return
}

// Must be called after any change to the walls, sources or grid.
problem_changed :: proc(app: ^App) {
	app.timings = {}
	reset(app)
}

is_active :: proc(app: ^App, algorithm: Algorithm) -> bool {
	return app.compare || algorithm == app.algorithm
}

is_finished :: proc(app: ^App) -> bool {
	for &run, algorithm in app.runs {
		if is_active(app, algorithm) && !run.solver.done do return false
	}
	return true
}

// Largest arrival time in all visible views, so that they share one colour scale.
max_time :: proc(app: ^App) -> (t: f64) {
	for run, algorithm in app.runs {
		if is_active(app, algorithm) do t = max(t, run.max_time)
	}
	return t > 0 ? t : 1
}

// Restart the selected algorithm, or all of them while comparing.
reset :: proc(app: ^App) {
	for algorithm in Algorithm {
		if is_active(app, algorithm) do start_run(app, algorithm)
	}
	app.elapsed = 0
}

start_run :: proc(app: ^App, algorithm: Algorithm) {
	run := &app.runs[algorithm]
	eikonal.solver_destroy(&run.solver)

	// Solve once in advance, to time the algorithm without the drawing in between and
	// so that colours do not shift while the front advances.
	preview: eikonal.Solver
	preview, run.measured = timed_solve(app, algorithm)
	defer eikonal.solver_destroy(&preview)
	run.max_time = 0
	for t in preview.nodes.arrival_time {
		if t < INF do run.max_time = max(run.max_time, t)
	}

	run.solver = make_solver(app, algorithm)
	update_path(app, run)
}

select_algorithm :: proc(app: ^App, algorithm: Algorithm) {
	if algorithm == app.algorithm do return
	app.algorithm = algorithm
	// while comparing, all algorithms are already up to date
	if !app.compare do reset(app)
}

// Switch between the selected algorithm and all of them. The others catch up with the
// selected one, so that a running or finished animation does not start again.
toggle_compare :: proc(app: ^App) {
	app.compare = !app.compare
	if app.compare {
		selected := &app.runs[app.algorithm].solver
		count := selected.done ? max(uint) : selected.iterations
		for algorithm in Algorithm {
			if algorithm == app.algorithm do continue
			start_run(app, algorithm)
			step_run(app, algorithm, count)
		}
	}
	if is_finished(app) do app.running = false
}

time_all :: proc(app: ^App) {
	for algorithm in Algorithm {
		solver, milliseconds := timed_solve(app, algorithm)
		eikonal.solver_destroy(&solver)
		app.timings[algorithm] = milliseconds
	}
}

// Advance every active algorithm by the same number of accepted or visited nodes.
step :: proc(app: ^App, count: uint) {
	for algorithm in Algorithm {
		if is_active(app, algorithm) do step_run(app, algorithm, count)
	}
	if is_finished(app) do app.running = false
}

step_run :: proc(app: ^App, algorithm: Algorithm, count: uint) {
	run := &app.runs[algorithm]
	if run.solver.done do return
	err := eikonal.solver_step(&run.solver, count)
	fmt.assertf(err == .None, "solver_step failed: %v", err)
	if run.solver.done do app.timings[algorithm] = run.measured
	// The path is final once the destination is reached, except that more of its
	// surroundings are known at the end.
	if run.path == nil || run.solver.done do update_path(app, run)
}

// Must be called for every active run after moving the destination.
update_path :: proc(app: ^App, run: ^Run) {
	delete(run.path)
	run.path, _ = eikonal.solver_path(&run.solver, app.destination)
}

toggle_running :: proc(app: ^App) {
	if is_finished(app) do reset(app)
	app.running = !app.running
}

// The slider is exponential: from one node per frame to the whole grid at once.
steps_per_frame :: proc(app: ^App) -> uint {
	return uint(math.round(math.pow(f64(app.n * app.n), f64(app.speed))))
}
