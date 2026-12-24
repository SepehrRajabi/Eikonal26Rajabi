package eikonal

import "core:log"
import "core:math"
import "core:slice"
import "core:testing"

// Max error against the exact distance to the domain centre on [0, 1]^ndim with
// unit slowness, starting from exact values in a ball of the given radius.
@(private = "file")
distance_error :: proc(t: ^testing.T, shape: []int, order: int, radius: f64) -> f64 {
	spacing: [MAX_ALLOWED_DIMENSIONS]f64
	for n, d in shape do spacing[d] = 1 / f64(n - 1)
	grid, gerr := make_grid(shape, spacing[:len(shape)])
	testing.expect_value(t, gerr, GridError.None)

	slowness := make([]f64, grid.count)
	defer delete(slowness)
	slice.fill(slowness, 1)
	exact := make([]f64, grid.count)
	defer delete(exact)
	arrival_time := make([]f64, grid.count)
	defer delete(arrival_time)
	for &e, i in exact {
		c := coords_of(&grid, i)
		for d in 0 ..< grid.ndim {
			x := f64(c[d]) * grid.spacing[d] - 0.5
			e += x * x
		}
		e = math.sqrt(e)
		arrival_time[i] = e <= radius ? e : INF
	}

	s, err := solver_init(
		grid,
		.Fast_Marching,
		{connectivity = .Face_Connectivity, max_iterations = uint(grid.count) + 1, order = order},
		slowness,
		arrival_time,
	)
	testing.expect_value(t, err, SolverError.None)
	defer solver_destroy(&s)
	testing.expect_value(t, solver_run(&s), SolverError.None)
	testing.expect(t, s.converged)

	worst := 0.0
	for e, i in exact do worst = max(worst, abs(s.nodes[i].arrival_time - e))
	return worst
}

@(test)
fmm_convergence_order :: proc(t: ^testing.T) {
	// 2D, 2D with different spacing per axis, and 3D; the fine grid halves the spacing
	cases := [][2][]int{{{81, 81}, {161, 161}}, {{41, 81}, {81, 161}}, {{41, 41, 41}, {81, 81, 81}}}
	for c in cases {
		for order in 1 ..= 2 {
			coarse := distance_error(t, c[0], order, 0.15)
			fine := distance_error(t, c[1], order, 0.15)
			rate := math.log2(coarse / fine)
			log.infof("%v order %d: %.3e -> %.3e, rate %.2f", c[1], order, coarse, fine, rate)
			testing.expect(t, rate > f64(order) - 0.25)
		}
	}
}

@(test)
fmm_exact_in_1d :: proc(t: ^testing.T) {
	for order in 1 ..= 2 {
		testing.expect(t, distance_error(t, {101}, order, 0) < 1e-12)
	}
}

@(test)
fmm_respects_walls :: proc(t: ^testing.T) {
	// column 2 is a wall, open only in the last row of the first grid
	for open in ([2]bool{true, false}) {
		grid, _ := make_grid({5, 5}, {1, 1})
		slowness := make([]f64, grid.count)
		defer delete(slowness)
		arrival_time := make([]f64, grid.count)
		defer delete(arrival_time)
		slice.fill(slowness, 1)
		slice.fill(arrival_time, INF)
		for r in 0 ..< (open ? 4 : 5) do slowness[index_of(&grid, {r, 2, 0})] = INF
		arrival_time[0] = 0
		arrival_time[2] = 0 // source inside the wall: must be ignored

		s, err := solver_init(
			grid,
			.Fast_Marching,
			{connectivity = .Face_Connectivity, max_iterations = 100, order = 1},
			slowness,
			arrival_time,
		)
		testing.expect_value(t, err, SolverError.None)
		defer solver_destroy(&s)
		testing.expect_value(t, solver_run(&s), SolverError.None)

		testing.expect(t, s.nodes[2].arrival_time == INF)
		testing.expect(t, arrival_time[2] == 0) // the input is copied, not changed
		behind := s.nodes[4].arrival_time
		if open {
			// longer than the shortest path around the wall, shorter than the grid path
			testing.expect(t, behind > 8 && behind <= 12)
		} else {
			testing.expect(t, behind == INF)
		}
	}
}

@(test)
upwind_methods_reject_bad_options :: proc(t: ^testing.T) {
	grid, _ := make_grid({2, 2}, {1, 1})
	slowness := []f64{1, 1, 1, 1}
	arrival_time := []f64{0, INF, INF, INF}
	for method in ([2]Method{.Fast_Marching, .Fast_Sweeping}) {
		bad_options := []Options {
			{connectivity = .Face_Connectivity, max_iterations = 10, order = 0},
			{connectivity = .Face_Connectivity, max_iterations = 10, order = 3},
			{connectivity = .Edge_Connectivity, max_iterations = 10, order = 1},
		}
		for options in bad_options {
			_, err := solver_init(grid, method, options, slowness, arrival_time)
			testing.expect_value(t, err, SolverError.Invalid_Argument)
		}
	}
	// second order is only available for fast marching
	options := Options{connectivity = .Face_Connectivity, max_iterations = 10, order = 2}
	_, err := solver_init(grid, .Fast_Sweeping, options, slowness, arrival_time)
	testing.expect_value(t, err, SolverError.Invalid_Argument)
}

@(test)
heap_pops_in_order :: proc(t: ^testing.T) {
	N :: 500
	key: [N]f64
	h, _ := heap_init(key[:])
	defer heap_destroy(&h)
	for &k, i in key {
		k = f64((i * 7919) % 1009)
		heap_push_or_decrease(&h, i)
	}
	for i := 0; i < N; i += 3 {
		key[i] -= 400
		heap_push_or_decrease(&h, i)
	}
	previous := -INF
	for heap_len(&h) > 0 {
		k := key[heap_pop(&h)]
		testing.expect(t, k >= previous)
		previous = k
	}
}
