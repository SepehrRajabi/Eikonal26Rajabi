package eikonal

import "core:slice"
import "core:testing"

@(test)
stepping_matches_full_run :: proc(t: ^testing.T) {
	grid, _ := make_grid({20, 30}, {1, 1})

	for method in ([3]Method{.Dijkstra, .Fast_Marching, .Fast_Sweeping}) {
		solvers: [2]Solver
		for &s in solvers {
			slowness := make([]f64, grid.count)
			defer delete(slowness)
			slice.fill(slowness, 1)
			arrival_time := make([]f64, grid.count)
			defer delete(arrival_time)
			slice.fill(arrival_time, INF)
			arrival_time[215] = 0
			err: SolverError
			s, err = solver_init(
				grid,
				method,
				{connectivity = .Face_Connectivity, max_iterations = 100_000, order = 1},
				slowness,
				arrival_time,
			)
			testing.expect_value(t, err, SolverError.None)
		}
		defer for &s in solvers do solver_destroy(&s)

		testing.expect_value(t, solver_run(&solvers[0]), SolverError.None)

		steps := 0
		for !solvers[1].done && steps <= 100 * grid.count {
			testing.expect_value(t, solver_step(&solvers[1], 1), SolverError.None)
			steps += 1
			testing.expect_value(t, solvers[1].iterations, uint(steps))
		}
		if method == .Fast_Sweeping {
			// ends with a complete sweep that changes nothing
			testing.expect(t, solvers[1].done && steps % grid.count == 0)
		} else {
			testing.expect_value(t, steps, grid.count)
		}
		testing.expect_value(t, solvers[1].options.max_iterations, 100_000)
		testing.expect(t, slice.equal(solvers[0].nodes.arrival_time, solvers[1].nodes.arrival_time))
	}
}
