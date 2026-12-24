package eikonal

import "core:math/rand"
import "core:testing"

// Fast sweeping, with and without locking, solves the same equations as fast marching, so
// they have to agree on any map.
@(test)
fsm_matches_first_order_fmm :: proc(t: ^testing.T) {
	Case :: struct {
		shape:   []int,
		spacing: []f64,
	}
	cases := []Case {
		{{200}, {0.1}},
		{{60, 60}, {1, 1}},
		{{40, 70}, {2, 0.5}},
		{{15, 20, 25}, {1, 1, 1}},
		{{20, 15, 12}, {0.5, 1, 3}},
	}
	for c in cases {
		for wall_fraction in ([3]f64{0, 0.2, 0.5}) {
			grid, _ := make_grid(c.shape, c.spacing)
			slowness := make([]f64, grid.count)
			defer delete(slowness)
			arrival_time := make([]f64, grid.count)
			defer delete(arrival_time)
			for i in 0 ..< grid.count {
				slowness[i] = rand.float64() < wall_fraction ? INF : rand.float64_range(1, 5)
				arrival_time[i] = INF
			}
			// sources with different initial times, some possibly inside walls
			for k in 0 ..< 3 do arrival_time[rand.int_max(grid.count)] = f64(k)

			solvers: [3]Solver
			defer for &s in solvers do solver_destroy(&s)
			for method, i in ([3]Method{.Fast_Marching, .Fast_Sweeping, .Fast_Sweeping}) {
				err: SolverError
				solvers[i], err = solver_init(
					grid,
					method,
					{
						connectivity = .Face_Connectivity,
						max_iterations = max(uint),
						order = 1,
						locking = i == 2,
					},
					slowness,
					arrival_time,
				)
				testing.expect_value(t, err, SolverError.None)
				testing.expect_value(t, solver_run(&solvers[i]), SolverError.None)
				testing.expect(t, solvers[i].converged)
			}

			marching := solvers[0].nodes
			for &s in solvers[1:] {
				for i in 0 ..< grid.count {
					expected, actual := marching[i].arrival_time, s.nodes[i].arrival_time
					testing.expectf(
						t,
						expected == actual || abs(expected - actual) <= 1e-9 * expected,
						"%v, walls %v, locking %v, node %d: got %v, expected %v",
						c.shape, wall_fraction, s.options.locking, i, actual, expected,
					)
					testing.expect_value(t, s.nodes[i].state, marching[i].state)
				}
			}
		}
	}
}

@(test)
fsm_stops_at_the_limit :: proc(t: ^testing.T) {
	grid, _ := make_grid({10, 10}, {1, 1})
	slowness: [100]f64 = 1
	arrival_time: [100]f64 = INF
	arrival_time[55] = 0
	options := Options{connectivity = .Face_Connectivity, max_iterations = 150, order = 1}
	s, err := solver_init(grid, .Fast_Sweeping, options, slowness[:], arrival_time[:])
	testing.expect_value(t, err, SolverError.None)
	defer solver_destroy(&s)
	testing.expect_value(t, solver_run(&s), SolverError.None)
	testing.expect(t, s.done && !s.converged)
}
