package eikonal

import "core:math"

MAX_ALLOWED_DIMENSIONS :: 3
INF :: math.INF_F64


GridError :: enum i32 {
	None              = 0,
	Invalid_Dimension = 1,
	Invalid_Shape     = 2,
	Invalid_Spacing   = 3,
}

Grid :: struct {
	ndim:    int,
	shape:   [MAX_ALLOWED_DIMENSIONS]int,
	spacing: [MAX_ALLOWED_DIMENSIONS]f64,
	stride:  [MAX_ALLOWED_DIMENSIONS]int,
	count:   int,
}

make_grid :: proc(shape: []int, spacing: []f64) -> (g: Grid, err: GridError) {
	if len(shape) < 1 || len(shape) > MAX_ALLOWED_DIMENSIONS {
		return {}, .Invalid_Dimension
	}
	if len(spacing) < 1 || len(spacing) > MAX_ALLOWED_DIMENSIONS {
		return {}, .Invalid_Spacing
	}

	g.ndim = len(shape)
	for d in 0 ..< MAX_ALLOWED_DIMENSIONS {
		// Check shape validity
		if shape[d] <= 0 {
			return {}, .Invalid_Shape
		}

		// Check spacing validity
		if spacing[d] <= 0.0 || spacing[d] > INF {
			return {}, .Invalid_Spacing
		}

		g.shape[d] = shape[d]
		g.spacing[d] = spacing[d]
	}

	g.stride[2] = 1
	g.stride[1] = g.shape[2]
	g.stride[0] = g.shape[1] * g.shape[2]
	g.count = g.shape[1] * g.shape[1] * g.shape[2]

	return g, .None
}
