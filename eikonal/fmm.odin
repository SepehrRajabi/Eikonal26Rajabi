package eikonal

local_update :: proc(
	grid: Grid,
	arrival_time: []f64,
	state: []NodeState,
	j: int,
	cn: [MAX_ALLOWED_DIMENSIONS]int,
	slowness: f64,
	order: int,
) -> (
	t: f64,
) {
	// TODO: completely implement
	return
}


fmm_iterate :: proc(s: ^Solver) -> SolverError {
	if s.done || heap_len(&s.heap) == 0 {
		return .None
	}

	for i in 0 ..< s.options.max_iterations {
		if s.done {
			return .None
		}
		if heap_len(&s.heap) == 0 {
			s.done = true
			return .Already_Done
		}

		candidate_node_idx := heap_pop(&s.heap)
		s.state[candidate_node_idx] = .Visited

		if s.accepted_at != nil {
			s.accepted_at[i] = s.epoch
		}
		s.epoch += 1
		s.iterations += 1

		candidate := coords_of(&s.grid, candidate_node_idx)
		for d in 0 ..< s.grid.ndim {
			for side in ([2]int{-1, 1}) {
				candidate_neighbour := candidate
				candidate_neighbour[d] += side
				if candidate_neighbour[d] < 0 || candidate_neighbour[d] >= s.grid.shape[d] {
					continue
				}
				j := int(i) + side * s.grid.stride[d]
				if s.state[j] == .Visited || s.slowness[j] >= INF {
					continue
				}
				t := local_update(
					s.grid,
					s.arrival_time,
					s.state,
					j,
					candidate_neighbour,
					s.slowness[j],
					s.options.order,
				)
				if t < s.arrival_time[j] {
					s.arrival_time[j] = t
					s.state[j] = .Candidate
					s.processed_at[j] = s.epoch
					err := heap_push_or_decrease(&s.heap, j)
					if err != nil {
						return .Runtime_Error
					}
				}
			}
		}
	}

	if heap_len(&s.heap) == 0 {
		s.done = true
		s.converged = true
	}

	return .None
}
