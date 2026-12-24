package eikonal

import "core:math"
import "core:slice"
import "core:testing"

// Length of the shortest grid path for a displacement of c nodes with unit spacing
// and slowness: diagonal moves along up to `connectivity` axes at once.
@(private = "file")
graph_distance :: proc(c: [MAX_ALLOWED_DIMENSIONS]int, connectivity: Connectivity) -> f64 {
	c := c
	slice.reverse_sort(c[:])
	switch connectivity {
	case .Face_Connectivity:
		return f64(c[0] + c[1] + c[2])
	case .Edge_Connectivity:
		// pair up moves on different axes as often as possible
		total := c[0] + c[1] + c[2]
		pairs := min(total / 2, c[1] + c[2])
		return f64(pairs) * math.SQRT_TWO + f64(total - 2 * pairs)
	case .Vertex_Connectivity:
		return(
			f64(c[2]) * math.sqrt(f64(3)) +
			f64(c[1] - c[2]) * math.SQRT_TWO +
			f64(c[0] - c[1]) \
		)
	}
	unreachable()
}

@(private = "file")
solve_from_corner :: proc(
	t: ^testing.T,
	shape: []int,
	spacing: []f64,
	connectivity: Connectivity,
) -> Solver {
	grid, gerr := make_grid(shape, spacing)
	testing.expect_value(t, gerr, GridError.None)
	slowness := make([]f64, grid.count)
	defer delete(slowness)
	slice.fill(slowness, 1)
	arrival_time := make([]f64, grid.count)
	defer delete(arrival_time)
	slice.fill(arrival_time, INF)
	arrival_time[0] = 0

	s, err := solver_init(
		grid,
		.Dijkstra,
		{connectivity = connectivity, max_iterations = uint(grid.count) + 1},
		slowness,
		arrival_time,
	)
	testing.expect_value(t, err, SolverError.None)
	testing.expect_value(t, solver_run(&s), SolverError.None)
	testing.expect(t, s.done && s.converged)
	return s
}

@(test)
dijkstra_matches_graph_distance :: proc(t: ^testing.T) {
	spacing := []f64{1, 1, 1}
	shapes := [][]int{{12}, {9, 12}, {7, 8, 9}}
	neighbours := [3][3]uint{{2, 0, 0}, {4, 8, 0}, {6, 18, 26}}
	for shape, i in shapes {
		for k in 1 ..= len(shape) {
			connectivity := Connectivity(k)
			s := solve_from_corner(t, shape, spacing[:len(shape)], connectivity)
			defer solver_destroy(&s)
			testing.expect_value(t, s.number_of_offsets, neighbours[i][k - 1])
			for time, node in s.nodes.arrival_time {
				expected := graph_distance(coords_of(&s.grid, node), connectivity)
				testing.expectf(
					t,
					abs(time - expected) < 1e-9,
					"%v %v node %d: got %v, expected %v",
					shape, connectivity, node, time, expected,
				)
			}
		}
	}
}

@(test)
dijkstra_uses_spacing_of_each_axis :: proc(t: ^testing.T) {
	s := solve_from_corner(t, {5, 5}, {3, 4}, .Edge_Connectivity)
	defer solver_destroy(&s)
	testing.expect_value(t, s.nodes[index_of(&s.grid, {4, 0, 0})].arrival_time, 12)
	testing.expect_value(t, s.nodes[index_of(&s.grid, {0, 4, 0})].arrival_time, 16)
	testing.expect_value(t, s.nodes[index_of(&s.grid, {4, 4, 0})].arrival_time, 20)

	// parents lead back to the source
	node := index_of(&s.grid, {4, 4, 0})
	steps := 0
	for s.nodes[node].parent != -1 && steps < s.grid.count {
		node = s.nodes[node].parent
		steps += 1
	}
	testing.expect_value(t, node, 0)
	testing.expect_value(t, steps, 4)
}
