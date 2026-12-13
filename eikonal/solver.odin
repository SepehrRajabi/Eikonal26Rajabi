package eikonal

import "base:runtime"


SolverError :: enum i32 {
	None                  = 0,
	Invalid_Method        = 1,
	Invalid_Grid          = 2,
	Invalid_Initial_Value = 3,
	Invalid_Argument      = 4,
	Already_Done          = 5,
}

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
	connectivity:   Connectivity,
	max_iterations: uint,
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

	return .None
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
	s.method = method
	s.grid = grid
	s.iterations = 0
	s.epoch = 0
	s.number_of_offsets = 0

	validate_options(&s) or_return
	s.options = options

	arrival_time_err := validate_arrival_time(&s, arrival_time)
	if arrival_time_err != .None {
		return s, .Invalid_Argument
	}
	s.arrival_time = arrival_time

	slowness_err := validate_slowness(&s.grid, slowness)
	if slowness_err != .None {
		return s, .Invalid_Argument
	}
	s.slowness = slowness

	s.done = false
	s.converged = false

	s.allocator = allocator
	heap_init(arrival_time, allocator)

	if err != nil {
		defer solver_destroy(&s)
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
	// fast_marching_iterate(s) or_return
	case .Fast_Sweeping:
	// fast_sweeping_iterate(s) or_return
	}

	s.iterations += 1

	if s.iterations >= s.options.max_iterations {
		s.done = true
	}

	return .None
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
