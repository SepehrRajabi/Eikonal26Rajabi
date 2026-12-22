package eikonal

import "core:math"


@(private)
calculate_offsets :: proc(s: ^Solver) {
	grid := &s.grid

	#unroll for x in -1 ..= 1 {
		#unroll for y in -1 ..= 1 {
			#unroll for z in -1 ..= 1 {
				direction := [MAX_ALLOWED_DIMENSIONS]int{x, y, z}

				// Count the axes this offset moves along: 1 for face, 2 for edge and
				// 3 for vertex neighbours, matching the values of Connectivity.
				axes := 0
				length := 0.0
				inside := true
				for d in 0 ..< MAX_ALLOWED_DIMENSIONS {
					if direction[d] != 0 {
						axes += 1
						length += grid.spacing[d] * grid.spacing[d]
						// the grid has no neighbours along unused dimensions
						inside &&= d < grid.ndim
					}
				}

				// `continue` is not allowed inside #unroll loops
				if inside && axes > 0 && axes <= int(s.options.connectivity) {
					delta := index_of(grid, direction)

					offset := Offset{direction, math.sqrt(length), delta}

					s.offsets[s.number_of_offsets] = offset

					s.number_of_offsets += 1
				}
			}
		}
	}
}

dijkstra_iterate :: proc(s: ^Solver) -> SolverError {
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

		// get the node with the smallest key and mark it as visited
		candidate_node_idx := heap_pop(&s.heap)
		s.state[candidate_node_idx] = .Visited

		// record the epoch at which this node was accepted, if requested
		if s.accepted_at != nil {
			s.accepted_at[candidate_node_idx] = s.epoch
		}
		s.epoch += 1
		s.iterations += 1

		// continue if the source was placed inside a wall
		if s.slowness[candidate_node_idx] >= INF {
			continue
		}

		candidate_coords := coords_of(&s.grid, candidate_node_idx)

		for neighbour in s.offsets[:s.number_of_offsets] {
			inside := true
			neighbour_coords := [MAX_ALLOWED_DIMENSIONS]int{}
			for d in 0 ..< s.grid.ndim {
				neighbour_coords[d] = candidate_coords[d] + neighbour.direction[d]
				if neighbour_coords[d] < 0 || neighbour_coords[d] >= s.grid.shape[d] {
					inside = false
					break
				}
			}
			if !inside {
				continue
			}

			j := index_of(&s.grid, neighbour_coords)
			if s.state[j] == .Visited {
				continue
			}

			if s.slowness[j] >= INF {
				continue
			}

			t :=
				s.arrival_time[candidate_node_idx] +
				neighbour.length * 0.5 * (s.slowness[candidate_node_idx] + s.slowness[j])

			if t < s.arrival_time[j] {
				s.arrival_time[j] = t
				s.state[j] = .Candidate
				s.parent[j] = candidate_node_idx
				s.processed_at[j] = s.epoch

				err := heap_push_or_decrease(&s.heap, j)
				if err != nil {
					return .Runtime_Error
				}
			}
		}
	}

	return .None
}
