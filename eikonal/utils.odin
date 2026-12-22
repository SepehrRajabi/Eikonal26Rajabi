package eikonal

@(private)
in_bounds :: proc(node: [MAX_ALLOWED_DIMENSIONS]int, dim: int, grid: Grid) -> bool {
	return !(node[dim] < 0 || node[dim] >= grid.shape[dim])
}

@(rodata)
FACE_OFFSETS := [2]int{-1, 1}
