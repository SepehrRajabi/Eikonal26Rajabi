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

	t := local_update(s.grid, s.nodes, j, coords, {.Visited, .Candidate}, 1)
	if t >= node.arrival_time * (1 - TOLERANCE) {
		return false
	}
	node.arrival_time = t
	node.state = .Candidate
	node.processed_at = s.epoch
	return true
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
