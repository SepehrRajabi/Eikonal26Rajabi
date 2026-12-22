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
	Candidate, // Node is in the heap and its value may change
	Far, // Node has not been processed yet
}

Options :: struct {
	connectivity:   Connectivity, // fast marching only supports Face_Connectivity
	max_iterations: uint,
	order:          int, // fast marching only: 1 or 2, order of the upwind differences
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
	heap:              IndexHeap,
	arrival_time:      []f64,
	state:             []NodeState,
	slowness:          []f64,
	allocator:         runtime.Allocator,

	// dijkstra-specific fields
	parent:            []int, // parent node index for each node, used for path reconstruction

	// extra fields for bookkeeping
	iterations:        uint,
	accepted_at:       []uint,
	processed_at:      []uint,
	epoch:             uint,
	converged:         bool,
	done:              bool,
}

// On entry arrival_time holds the initial condition: a finite value at every
// source node and INF everywhere else. On success the solver takes ownership of
// slowness and arrival_time, which must have been allocated with `allocator`;
// on failure they still belong to the caller.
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

	heap, herr := heap_init(arrival_time, allocator)
	if herr != nil {
		return s, .Runtime_Error
	}
	s.heap = heap

	if s.state, merr = make([]NodeState, s.grid.count, allocator); merr != nil {
		return s, .Out_Of_Memory
	}
	if s.processed_at, merr = make([]uint, s.grid.count, allocator); merr != nil {
		return s, .Out_Of_Memory
	}

	if method == .Dijkstra {
		if s.parent, merr = make([]int, s.grid.count, allocator); merr != nil {
			return s, .Out_Of_Memory
		}
		for &p in s.parent {
			p = -1
		}
		calculate_offsets(&s)
	}

	initiate_process_time(&s)

	initiate_sources(&s, arrival_time, slowness) or_return

	s.arrival_time = arrival_time
	s.slowness = slowness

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
	// fast_sweeping_iterate(s) or_return
	}

	s.iterations += 1

	if s.iterations >= s.options.max_iterations {
		s.done = true
	}

	return .None
}

// Accept at most `count` further nodes, so a front can be shown while it advances.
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
		return .Invalid_Method // not implemented yet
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
	delete(s.arrival_time, s.allocator)
	delete(s.state, s.allocator)
	delete(s.slowness, s.allocator)
	delete(s.accepted_at, s.allocator)
	delete(s.processed_at, s.allocator)
	delete(s.parent, s.allocator)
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

// Queue every node with a finite initial arrival time. Sources inside walls are discarded.
@(private)
initiate_sources :: proc(s: ^Solver, arrival_time, slowness: []f64) -> SolverError {
	for &t, i in arrival_time {
		s.state[i] = .Far
		if slowness[i] >= INF {
			t = INF
		}
		if t < INF {
			s.state[i] = .Candidate
			if heap_push_or_decrease(&s.heap, i) != nil {
				return .Out_Of_Memory
			}
		}
	}
	return .None
}

initiate_process_time :: proc(s: ^Solver) {
	// nothing has been processed yet
	for &v in s.processed_at {
		v = NEVER_PROCESSED
	}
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

	if s.method == .Fast_Marching {
		// the Godunov update only uses axis neighbours
		if s.options.connectivity != .Face_Connectivity {
			return .Invalid_Argument
		}
		if s.options.order < 1 || s.options.order > 2 {
			return .Invalid_Argument
		}
	}

	return .None
}
