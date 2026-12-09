package eikonal

SolverError :: enum i32 {
	None                  = 0,
	Invalid_Method        = 1,
	Invalid_Grid          = 2,
	Invalid_Initial_Value = 3,
}

//   connectivity = 1  →  4 neighbours in 2D,  6 in 3D (axis neighbours)
//   connectivity = 2  →  8 neighbours in 2D, 18 in 3D
//   connectivity = 3  →                      26 in 3D
Connectivity :: enum i32 {
	Face_Connectivity   = 1,
	Edge_Connectivity   = 2,
	Vertex_Connectivity = 3,
}

Options :: struct {
	connectivity:   Connectivity,
	max_iterations: uint,
}


Method :: enum i32 {
	Fast_Marching = 0,
	Fast_Sweeping = 1,
	Dijkstra      = 2,
}

Solver :: struct {
	method:     Method,
	grid:       Grid,
	options:    Options,
	iterations: uint,
	done:       bool,
}

solver_init :: proc(
	method: Method,
	grid: Grid,
	options: Options,
) -> (
	s: Solver,
	err: SolverError,
) {
	s = Solver{}

	s.method = method
	s.grid = grid
	s.iterations = 0
	s.options = options
	s.done = false

	return s, .None
}

solver_iterate :: proc(s: ^Solver) -> SolverError {
	if s.done {
		return .None
	}

	switch s.method {
	case .Fast_Marching:
		fast_marching_iterate(s) or_return
	case .Fast_Sweeping:
		fast_sweeping_iterate(s) or_return
	case .Dijkstra:
		dijkstra_iterate(s) or_return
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
