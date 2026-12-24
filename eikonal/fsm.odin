package eikonal

// Updates that lower the arrival time by less than this fraction are ignored, so that
// rounding errors cannot cause further sweeps.
@(private = "file")
TOLERANCE :: 1e-12

// Visit the next nodes of the current sweep, at most max_iterations of them.
//
// Fast sweeping needs no heap. It visits all nodes in a fixed order and updates each of
// them from its neighbours, whose values do not have to be final. A sweep carries the
// solution along all characteristics that agree with its direction, so the direction
// changes from sweep to sweep. The solve is complete once a whole sweep has changed
// nothing: every node then satisfies the same equation as in first-order fast marching.
//
// With Options.locking, a node is only updated if one of its neighbours has improved since
// its last update. The other nodes are locked. They are still visited, but updating them
// would not change anything. The result and the number of sweeps are the same up to rounding.
fsm_iterate :: proc(s: ^Solver) -> SolverError {
	if s.done {
		return .None
	}

	for _ in 0 ..< s.options.max_iterations {
		s.epoch += 1
		s.iterations += 1
		if fsm_update(s, sweep_coords(&s.grid, s.sweep, s.sweep_position)) {
			s.sweep_changed = true
		}

		s.sweep_position += 1
		if s.sweep_position < s.grid.count do continue

		if !s.sweep_changed {
			fsm_finish(s)
			break
		}
		s.sweep += 1
		s.sweep_position = 0
		s.sweep_changed = false
	}

	return .None
}

// Coordinates of the node at a position of a sweep. Bit d of the sweep number decides
// whether axis d is traversed backwards, which gives all 2^ndim directions in turn.
@(private = "file")
sweep_coords :: proc(g: ^Grid, sweep: uint, position: int) -> [MAX_ALLOWED_DIMENSIONS]int {
	c := coords_of(g, position)
	for d in 0 ..< g.ndim {
		if sweep >> uint(d) & 1 == 1 do c[d] = g.shape[d] - 1 - c[d]
	}
	return c
}

// Returns whether the arrival time has changed.
@(private = "file")
fsm_update :: proc(s: ^Solver, coords: [MAX_ALLOWED_DIMENSIONS]int) -> bool {
	j := index_of(&s.grid, coords)
	node := &s.nodes[j]
	// Only sources are Visited during the sweeps. They keep their prescribed value.
	if node.state == .Visited || node.slowness >= INF {
		return false
	}
	if s.options.locking {
		if node.locked do return false
		node.locked = true
	}

	t := local_update(s.grid, s.nodes, j, coords, {.Visited, .Candidate}, 1)
	if t >= node.arrival_time * (1 - TOLERANCE) {
		return false
	}
	node.arrival_time = t
	node.state = .Candidate
	node.processed_at = s.epoch
	if s.options.locking do unlock_neighbours(s, j, coords)
	return true
}

// Unlock the neighbours that may improve because node j has. The update is upwind, so
// earlier neighbours do not depend on j.
@(private = "file")
unlock_neighbours :: proc(s: ^Solver, j: int, coords: [MAX_ALLOWED_DIMENSIONS]int) {
	t := s.nodes[j].arrival_time
	for d in 0 ..< s.grid.ndim {
		for side in FACE_OFFSETS {
			neighbour := coords
			neighbour[d] += side
			if !in_bounds(neighbour, d, s.grid) do continue
			node := &s.nodes[j + side * s.grid.stride[d]]
			if node.arrival_time > t do node.locked = false
		}
	}
}

// Lock everything except the neighbours of the sources.
@(private)
initiate_locks :: proc(s: ^Solver) {
	for &locked in s.nodes.locked do locked = true
	for i in 0 ..< s.grid.count {
		if s.nodes[i].arrival_time < INF do unlock_neighbours(s, i, coords_of(&s.grid, i))
	}
}

// All values have become final at the same time.
@(private = "file")
fsm_finish :: proc(s: ^Solver) {
	for &state in s.nodes.state {
		if state == .Candidate do state = .Visited
	}
	s.done = true
	s.converged = true
}
