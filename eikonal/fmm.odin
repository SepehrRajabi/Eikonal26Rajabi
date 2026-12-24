package eikonal

import "core:math"

// Godunov upwind update of node j (multi-index cn) from its axis neighbours. Only those
// whose state is in `usable` are taken into account.
//
// Along each axis the one-sided difference towards the smaller neighbour has the
// form sqrt(w) * (t - a), where
//   first order:  a = t1,               w = 1 / h^2
//   second order: a = (4 * t1 - t2) / 3, w = 9 / (4 * h^2)
// so the discrete eikonal equation is sum_d w_d * max(t - a_d, 0)^2 = slowness^2.
// The second-order stencil is only used where t2 is usable and t2 <= t1.
//
// Returns INF if no neighbour is usable.
local_update :: proc(
	grid: Grid,
	nodes: #soa[]Node,
	j: int,
	cn: [MAX_ALLOWED_DIMENSIONS]int,
	usable: bit_set[NodeState],
	order: int,
) -> (
	t: f64,
) {
	Term :: struct {
		a, w: f64,
	}
	terms: [MAX_ALLOWED_DIMENSIONS]Term
	n := 0

	for d in 0 ..< grid.ndim {
		// upwind neighbour: the smaller of the two usable ones along this axis
		t1 := INF
		upwind_side := 0
		for side in FACE_OFFSETS {
			neighbour := cn
			neighbour[d] += side
			if !in_bounds(neighbour, d, grid) do continue

			k := j + side * grid.stride[d]
			if nodes[k].state in usable && nodes[k].arrival_time < t1 {
				t1 = nodes[k].arrival_time
				upwind_side = side
			}
		}
		if upwind_side == 0 do continue

		h := grid.spacing[d]
		term := Term{t1, 1 / (h * h)}

		if order >= 2 {
			second := cn
			second[d] += 2 * upwind_side
			if in_bounds(second, d, grid) {
				k := j + 2 * upwind_side * grid.stride[d]
				if nodes[k].state in usable && nodes[k].arrival_time <= t1 {
					term = {(4 * t1 - nodes[k].arrival_time) / 3, 9 / (4 * h * h)}
				}
			}
		}

		// insert, keeping the terms sorted by a
		slot := n
		for slot > 0 && terms[slot - 1].a > term.a {
			terms[slot] = terms[slot - 1]
			slot -= 1
		}
		terms[slot] = term
		n += 1
	}

	if n == 0 do return INF

	// Add axes in increasing order of a, stopping once the next one is no longer
	// upwind of the solution. Working relative to the smallest a avoids cancellation.
	base := terms[0].a
	t = INF
	A, B, C := 0.0, 0.0, -nodes[j].slowness * nodes[j].slowness
	for term in terms[:n] {
		if t <= term.a do break
		a := term.a - base
		A += term.w
		B += term.w * a
		C += term.w * a * a
		t = base + (B + math.sqrt(max(B * B - A * C, 0))) / A
	}
	return t
}


fmm_iterate :: proc(s: ^Solver) -> SolverError {
	if s.done {
		return .None
	}

	for _ in 0 ..< s.options.max_iterations {
		if heap_len(&s.heap) == 0 {
			break
		}

		candidate_node_idx := heap_pop(&s.heap)
		s.nodes[candidate_node_idx].state = .Visited

		if s.accepted_at != nil {
			s.accepted_at[candidate_node_idx] = s.epoch
		}
		s.epoch += 1
		s.iterations += 1

		candidate := coords_of(&s.grid, candidate_node_idx)
		for d in 0 ..< s.grid.ndim {
			for side in FACE_OFFSETS {
				candidate_neighbour := candidate
				candidate_neighbour[d] += side
				if !in_bounds(candidate_neighbour, d, s.grid) do continue

				j := candidate_node_idx + side * s.grid.stride[d]
				node := &s.nodes[j]
				if node.state == .Visited || node.slowness >= INF {
					continue
				}
				// Sources are boundary data and keep their prescribed value. They are the
				// only queued nodes that were never updated.
				if node.state == .Candidate && node.processed_at == NEVER_PROCESSED {
					continue
				}
				t := local_update(
					s.grid,
					s.nodes,
					j,
					candidate_neighbour,
					{.Visited},
					s.options.order,
				)
				if t < node.arrival_time {
					node.arrival_time = t
					node.state = .Candidate
					node.processed_at = s.epoch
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
