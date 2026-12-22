package eikonal

import "core:math"

// A position in units of nodes: node (i, j, k) is at {i, j, k}.
Point :: [MAX_ALLOWED_DIMENSIONS]f64

// Length of one step of the gradient descent, in units of the smallest spacing.
@(private = "file")
STEP :: 0.5

// Reconstruct the fastest path from node `from` back to the source that reached it.
//
// Dijkstra stores the predecessor of every node, so its path follows the grid. Fast
// marching has no predecessors. Its path follows the steepest descent of the arrival
// time instead and can pass between the nodes.
//
// `ok` is false if `from` has not been visited (yet). The caller owns `path`.
solver_path :: proc(
	s: ^Solver,
	from: int,
	allocator := context.allocator,
) -> (
	path: []Point,
	ok: bool,
) {
	if s.state[from] != .Visited do return nil, false

	points := make([dynamic]Point, allocator)
	if s.method == .Dijkstra {
		for node := from; node != -1; node = s.parent[node] {
			append(&points, point_of(&s.grid, node))
		}
		ok = true
	} else {
		ok = descend(s, from, &points)
	}

	if !ok {
		delete(points)
		return nil, false
	}
	return points[:], true
}

@(private = "file")
point_of :: proc(g: ^Grid, node: int) -> (p: Point) {
	for c, d in coords_of(g, node) do p[d] = f64(c)
	return
}

@(private = "file")
nearest_node :: proc(g: ^Grid, p: Point) -> int {
	c: [MAX_ALLOWED_DIMENSIONS]int
	for d in 0 ..< g.ndim do c[d] = clamp(int(math.round(p[d])), 0, g.shape[d] - 1)
	return index_of(g, c)
}

@(private = "file")
descend :: proc(s: ^Solver, from: int, points: ^[dynamic]Point) -> bool {
	g := &s.grid
	min_spacing := INF
	for d in 0 ..< g.ndim do min_spacing = min(min_spacing, g.spacing[d])

	p := point_of(g, from)
	t := s.arrival_time[from]
	append(points, p)

	// Every step lowers t, the limit is only a safeguard.
	for _ in 0 ..< 8 * g.count {
		if source, found := source_near(s, p, t); found {
			end := point_of(g, source)
			if end != p do append(points, end)
			return true
		}

		node := nearest_node(g, p)
		_, direction := interpolate(s, p)
		length := 0.0
		for d in 0 ..< g.ndim do length += direction[d] * direction[d]
		if length > 0 {
			next := p
			for d in 0 ..< g.ndim {
				next[d] += STEP * min_spacing * direction[d] / math.sqrt(length) / g.spacing[d]
				next[d] = clamp(next[d], 0, f64(g.shape[d] - 1))
			}
			next_t, _ := interpolate(s, next)
			enough := 0.1 * STEP * min_spacing * s.slowness[node]
			if s.state[nearest_node(g, next)] == .Visited && next_t < t && t - next_t >= enough {
				p, t = next, next_t
				append(points, p)
				continue
			}
		}

		// The interpolation fails next to walls and where fronts have met. Follow the
		// nodes there: every visited node except a source has an earlier neighbour.
		for {
			next := earliest_neighbour(s, node)
			if next == -1 do return false
			node = next
			append(points, point_of(g, node))
			if s.arrival_time[node] < t || is_source(s, node) do break
		}
		p, t = point_of(g, node), s.arrival_time[node]
	}
	return false
}

// Sources are the only visited nodes that fast marching never updated.
@(private = "file")
is_source :: proc(s: ^Solver, node: int) -> bool {
	return s.state[node] == .Visited && s.processed_at[node] == NEVER_PROCESSED
}

// A source at most one node away from p that is not later than t.
@(private = "file")
source_near :: proc(s: ^Solver, p: Point, t: f64) -> (source: int, found: bool) {
	g := &s.grid
	node := nearest_node(g, p)
	if is_source(s, node) do return node, true

	center := coords_of(g, node)
	for d in 0 ..< g.ndim {
		for side in FACE_OFFSETS {
			c := center
			c[d] += side
			if !in_bounds(c, d, g^) do continue
			i := index_of(g, c)
			if !is_source(s, i) || s.arrival_time[i] > t do continue

			distance := 0.0
			for e in 0 ..< g.ndim do distance += (p[e] - f64(c[e])) * (p[e] - f64(c[e]))
			if distance <= 1 do return i, true
		}
	}
	return -1, false
}

// The axis neighbour with the smallest arrival time, or -1 if none is earlier than node.
@(private = "file")
earliest_neighbour :: proc(s: ^Solver, node: int) -> int {
	best := -1
	t := s.arrival_time[node]
	center := coords_of(&s.grid, node)
	for d in 0 ..< s.grid.ndim {
		for side in FACE_OFFSETS {
			c := center
			c[d] += side
			if !in_bounds(c, d, s.grid) do continue
			i := node + side * s.grid.stride[d]
			if s.state[i] == .Visited && s.arrival_time[i] < t {
				t = s.arrival_time[i]
				best = i
			}
		}
	}
	return best
}

// Arrival time and direction of steepest descent at p, interpolated linearly between
// the visited nodes around it.
@(private = "file")
interpolate :: proc(s: ^Solver, p: Point) -> (t: f64, direction: Point) {
	g := &s.grid
	total := 0.0
	corners: for corner in 0 ..< 1 << uint(g.ndim) {
		c: [MAX_ALLOWED_DIMENSIONS]int
		weight := 1.0
		for d in 0 ..< g.ndim {
			low := math.floor(p[d])
			upper := corner >> uint(d) & 1
			c[d] = int(low) + upper
			weight *= upper == 1 ? p[d] - low : 1 - (p[d] - low)
			if weight == 0 || !in_bounds(c, d, g^) do continue corners
		}
		node := index_of(g, c)
		if s.state[node] != .Visited do continue

		total += weight
		t += weight * s.arrival_time[node]
		direction += weight * node_descent(s, node, c)
	}
	if total == 0 do return INF, {}
	return t / total, direction / total
}

// Negative gradient at a node from the same upwind neighbours as local_update.
@(private = "file")
node_descent :: proc(
	s: ^Solver,
	node: int,
	center: [MAX_ALLOWED_DIMENSIONS]int,
) -> (
	direction: Point,
) {
	for d in 0 ..< s.grid.ndim {
		earliest := s.arrival_time[node]
		for side in FACE_OFFSETS {
			c := center
			c[d] += side
			if !in_bounds(c, d, s.grid) do continue
			i := node + side * s.grid.stride[d]
			if s.state[i] == .Visited && s.arrival_time[i] < earliest {
				earliest = s.arrival_time[i]
				direction[d] = f64(side) * (s.arrival_time[node] - earliest) / s.grid.spacing[d]
			}
		}
	}
	return
}
