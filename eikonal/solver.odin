package eikonal

import "base:runtime"


SolverError :: enum i32 {
	None                  = 0,
	Invalid_Method        = 1,
	Invalid_Grid          = 2,
	Invalid_Initial_Value = 3,
	Invalid_Argument      = 4,
	Already_Done          = 5,
	Runtime_Error         = 6,
	Out_Of_Memory         = 7,
}

// Value of processed_at for nodes that have not been updated yet
NEVER_PROCESSED :: max(uint)

Connectivity :: enum i32 {
	Face_Connectivity   = 1, // 4 neighbours in 2D,  6 in 3D (axis neighbours)
	Edge_Connectivity   = 2, // 8 neighbours in 2D, 18 in 3D
	Vertex_Connectivity = 3, //                      26 in 3D
}

NodeState :: enum u8 {
	Visited, // Node has been processed and its value is final
	Candidate, // Node has a value that may still change; in the heap if the method uses one
	Far, // Node has not been processed yet
}

// Everything the solver stores for one node. Solver.nodes is an #soa slice, so every field
// lies in memory as an array of its own and can be used as one, as in s.nodes.arrival_time.
Node :: struct {
	arrival_time: f64,
	slowness:     f64,
	state:        NodeState,
	processed_at: uint, // epoch of the last update, or NEVER_PROCESSED
	parent:       int, // predecessor on the fastest path or -1, only set by Dijkstra
	locked:       bool, // skipped by fast sweeping, only used with Options.locking
}

Options :: struct {
	connectivity:   Connectivity, // Dijkstra only, the other methods need Face_Connectivity
	max_iterations: uint, // limit on accepted nodes, or on visited nodes for fast sweeping
	order:          int, // of the upwind differences: 1 or 2, fast sweeping only supports 1
	locking:        bool, // fast sweeping only: skip nodes that cannot have changed
}

@(private)
Offset :: struct {
	direction: [MAX_ALLOWED_DIMENSIONS]int, // direction vector to neighbour
	length:    f64, // physical distance to neighbour
	delta:     int, // index offset to neighbour in the flattened array
}

Method :: enum i32 {
	Fast_Marching = 0,
	Fast_Sweeping = 1,
	Dijkstra      = 2,
}

Solver :: struct {
	grid:              Grid,
	method:            Method,
	options:           Options,
	offsets:           [26]Offset, // can have length up to 26 in 3D so we can fix its size
	number_of_offsets: uint,

	// solver state
	nodes:             #soa[]Node,
	heap:              IndexHeap, // ordered by nodes.arrival_time, not used by fast sweeping
	allocator:         runtime.Allocator,

	// fast sweeping only
	sweep:             uint, // number of completed sweeps
	sweep_position:    int, // number of nodes visited in the current sweep
	sweep_changed:     bool, // whether the current sweep has changed any node

	// extra fields for bookkeeping
	iterations:        uint,
	accepted_at:       []uint,
	epoch:             uint,
	converged:         bool,
	done:              bool,
}

// On entry arrival_time holds the initial condition: a finite value at every
// source node and INF everywhere else. The solver copies slowness and arrival_time,
// so both still belong to the caller.
solver_init :: proc(
	grid: Grid,
	method: Method,
	options: Options,
	slowness: []f64,
	arrival_time: []f64,
	allocator := context.allocator,
) -> (
	s: Solver,
	err: SolverError,
) {
	merr: runtime.Allocator_Error

	s.allocator = allocator
	s.method = method
	s.grid = grid
	s.iterations = 0
	s.epoch = 0
	s.number_of_offsets = 0

	defer if err != nil {
		solver_destroy(&s)
	}

	s.options = options
	validate_options(&s) or_return

	arrival_time_err := validate_arrival_time(&s, arrival_time)
	if arrival_time_err != .None {
		return s, .Invalid_Argument
	}

	slowness_err := validate_slowness(&s.grid, slowness)
	if slowness_err != .None {
		return s, .Invalid_Argument
	}

	s.done = false
	s.converged = false

	if s.nodes, merr = make(#soa[]Node, s.grid.count, allocator); merr != nil {
		return s, .Out_Of_Memory
	}
	for i in 0 ..< s.grid.count {
		s.nodes[i] = Node {
			arrival_time = arrival_time[i],
			slowness     = slowness[i],
			state        = .Far,
			processed_at = NEVER_PROCESSED,
			parent       = -1,
		}
	}

	if method != .Fast_Sweeping {
		heap, herr := heap_init(s.nodes.arrival_time, allocator)
		if herr != nil {
			return s, .Runtime_Error
		}
		s.heap = heap
	}

	if method == .Dijkstra {
		calculate_offsets(&s)
	}

	initiate_sources(&s) or_return
	if method == .Fast_Sweeping && options.locking {
		initiate_locks(&s)
	}

	return s, .None
}

solver_iterate :: proc(s: ^Solver) -> SolverError {
	if s.done {
		return .None
	}

	switch s.method {
	case .Dijkstra:
		dijkstra_iterate(s) or_return
	case .Fast_Marching:
		fmm_iterate(s) or_return
	case .Fast_Sweeping:
		fsm_iterate(s) or_return
	}

	s.iterations += 1

	if s.iterations >= s.options.max_iterations {
		s.done = true
	}

	return .None
}

// Accept at most `count` further nodes, so a front can be shown while it advances. Fast
// sweeping visits that many nodes instead.
// Unlike solver_iterate this never gives up: s.done is only set once the solve is
// complete.
solver_step :: proc(s: ^Solver, count: uint) -> SolverError {
	max_iterations := s.options.max_iterations
	s.options.max_iterations = count
	defer s.options.max_iterations = max_iterations

	switch s.method {
	case .Dijkstra:
		return dijkstra_iterate(s)
	case .Fast_Marching:
		return fmm_iterate(s)
	case .Fast_Sweeping:
		return fsm_iterate(s)
	}
	return .Invalid_Method
}

// Run the solver until completion
solver_run :: proc(s: ^Solver) -> SolverError {
	for !s.done {
		solver_iterate(s) or_return
	}
	return .None

}

solver_destroy :: proc(s: ^Solver) {
	heap_destroy(&s.heap, s.allocator)
	delete(s.nodes, s.allocator)
	delete(s.accepted_at, s.allocator)
	s^ = {}
}


validate_arrival_time :: proc(s: ^Solver, arrival_time: []f64) -> SolverError {
	if len(arrival_time) != s.grid.count {
		return .Invalid_Initial_Value
	}
	for t in arrival_time {
		if t < 0.0 || t > INF {
			return .Invalid_Initial_Value
		}
	}
	return .None
}

// Queue every node with a finite initial arrival time. Fast sweeping has no queue and marks
// them as final. Sources inside walls are discarded.
@(private)
initiate_sources :: proc(s: ^Solver) -> SolverError {
	for i in 0 ..< s.grid.count {
		node := &s.nodes[i]
		if node.slowness >= INF {
			node.arrival_time = INF
		}
		if node.arrival_time >= INF {
			continue
		}
		if s.method == .Fast_Sweeping {
			node.state = .Visited
		} else {
			node.state = .Candidate
			if heap_push_or_decrease(&s.heap, i) != nil {
				return .Out_Of_Memory
			}
		}
	}
	return .None
}

validate_options :: proc(s: ^Solver) -> SolverError {
	if s.options.max_iterations == 0 {
		return .Invalid_Argument
	}

	if s.options.connectivity < .Face_Connectivity ||
	   s.options.connectivity > .Vertex_Connectivity ||
	   int(s.options.connectivity) > s.grid.ndim {
		return .Invalid_Argument
	}

	if s.method != .Dijkstra {
		// the Godunov update only uses axis neighbours
		if s.options.connectivity != .Face_Connectivity {
			return .Invalid_Argument
		}
		max_order := s.method == .Fast_Marching ? 2 : 1
		if s.options.order < 1 || s.options.order > max_order {
			return .Invalid_Argument
		}
	}

	return .None
}
