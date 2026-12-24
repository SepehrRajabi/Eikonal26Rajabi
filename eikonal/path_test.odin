package eikonal

import "core:log"
import "core:math"
import "core:slice"
import "core:testing"

@(private = "file")
solve :: proc(
	t: ^testing.T,
	shape: []int,
	spacing: []f64,
	source: int,
	method: Method,
	order: int,
	walls: []int = nil,
) -> Solver {
	grid, _ := make_grid(shape, spacing)
	slowness := make([]f64, grid.count)
	defer delete(slowness)
	slice.fill(slowness, 1)
	for w in walls do slowness[w] = INF
	arrival_time := make([]f64, grid.count)
	defer delete(arrival_time)
	slice.fill(arrival_time, INF)
	arrival_time[source] = 0
	s, err := solver_init(
		grid,
		method,
		{connectivity = .Face_Connectivity, max_iterations = max(uint), order = order},
		slowness,
		arrival_time,
	)
	testing.expect_value(t, err, SolverError.None)
	testing.expect_value(t, solver_run(&s), SolverError.None)
	return s
}

@(private = "file")
path_length :: proc(g: Grid, path: []Point) -> (length: f64) {
	for i in 1 ..< len(path) {
		sum := 0.0
		for d in 0 ..< g.ndim {
			delta := (path[i][d] - path[i - 1][d]) * g.spacing[d]
			sum += delta * delta
		}
		length += math.sqrt(sum)
	}
	return
}

// Without walls the fastest path is a straight line, from every node.
@(test)
fmm_path_is_straight :: proc(t: ^testing.T) {
	Case :: struct {
		shape:   []int,
		spacing: []f64,
		source:  [3]int,
	}
	cases := []Case {
		{{50}, {1}, {20, 0, 0}},
		{{60, 60}, {1, 1}, {20, 25, 0}},
		{{40, 60}, {2, 1}, {5, 50, 0}},
		{{16, 18, 20}, {1, 1, 1}, {3, 4, 5}},
	}
	for c in cases {
		for order in 1 ..= 2 {
			grid, _ := make_grid(c.shape, c.spacing)
			source := index_of(&grid, c.source)
			s := solve(t, c.shape, c.spacing, source, .Fast_Marching, order)
			defer solver_destroy(&s)

			worst := 0.0
			for node in 0 ..< grid.count {
				path, ok := solver_path(&s, node)
				defer delete(path)
				if !testing.expect(t, ok) do continue
				start, end := coords_of(&grid, node), c.source
				distance := 0.0
				for d in 0 ..< grid.ndim {
					testing.expect_value(t, path[0][d], f64(start[d]))
					testing.expect_value(t, path[len(path) - 1][d], f64(end[d]))
					delta := f64(start[d] - end[d]) * grid.spacing[d]
					distance += delta * delta
				}
				distance = math.sqrt(distance)
				length := path_length(grid, path)
				testing.expect(t, length >= distance - 1e-9)
				if distance > 10 do worst = max(worst, length / distance - 1)
			}
			log.infof("%v order %d: at most %.2f%% too long", c.shape, order, 100 * worst)
			testing.expect(t, worst < 0.05)
		}
	}
}

@(test)
dijkstra_path_length_is_arrival_time :: proc(t: ^testing.T) {
	s := solve(t, {20, 30}, {1, 2}, 215, .Dijkstra, 0)
	defer solver_destroy(&s)
	for time, node in s.nodes.arrival_time {
		path, ok := solver_path(&s, node)
		defer delete(path)
		testing.expect(t, ok)
		testing.expect(t, abs(path_length(s.grid, path) - time) < 1e-9)
	}
}

@(test)
path_goes_around_walls :: proc(t: ^testing.T) {
	N :: 41
	// a wall in the middle with a gap at one end, and a closed box in a corner
	walls: [dynamic]int
	defer delete(walls)
	for i in 0 ..< N - 5 do append(&walls, i * N + N / 2)
	for i in 0 ..= 3 do append(&walls, 3 * N + i, i * N + 3)

	for method in ([3]Method{.Dijkstra, .Fast_Marching, .Fast_Sweeping}) {
		for order in 1 ..= (method == .Fast_Marching ? 2 : 1) {
			source := 10 * N + 5
			s := solve(t, {N, N}, {1, 1}, source, method, order, walls[:])
			defer solver_destroy(&s)
			for node in 0 ..< s.grid.count {
				path, ok := solver_path(&s, node)
				defer delete(path)
				testing.expect_value(t, ok, s.nodes[node].arrival_time < INF)
				for p, i in path {
					// also check halfway to the next point
					q := (p + path[min(i + 1, len(path) - 1)]) / 2
					for r in ([2]Point{p, q}) {
						c := [3]int{int(math.round(r.x)), int(math.round(r.y)), 0}
						testing.expect(t, s.nodes[index_of(&s.grid, c)].slowness < INF)
					}
				}
				if ok && method != .Dijkstra {
					testing.expect(t, path_length(s.grid, path) <= 1.05 * s.nodes[node].arrival_time + 1)
				}
			}
			_, inside_box := solver_path(&s, 0)
			testing.expect(t, !inside_box)
		}
	}
}
