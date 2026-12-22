package eikonal

import "core:math"

MAX_ALLOWED_DIMENSIONS :: 3
INF :: math.INF_F64


GridError :: enum i32 {
	None              = 0,
	Invalid_Dimension = 1,
	Invalid_Shape     = 2,
	Invalid_Spacing   = 3,
	Invalid_Argument  = 4,
	Invalid_Slowness  = 5,
}

Grid :: struct {
	ndim:    int,
	shape:   [MAX_ALLOWED_DIMENSIONS]int,
	spacing: [MAX_ALLOWED_DIMENSIONS]f64,
	stride:  [MAX_ALLOWED_DIMENSIONS]int,
	count:   int,
}

@(private = "file")
make_stride_from_shape :: proc(
	shape: [MAX_ALLOWED_DIMENSIONS]int,
) -> (
	stride: [MAX_ALLOWED_DIMENSIONS]int,
) {
	stride[MAX_ALLOWED_DIMENSIONS - 1] = 1

	#reverse for _, i in shape {
		if i == MAX_ALLOWED_DIMENSIONS - 1 do continue
		stride[i] = stride[i + 1] * shape[i + 1]
	}

	return stride
}

@(private = "file")
make_count_from_shape :: proc(shape: [MAX_ALLOWED_DIMENSIONS]int) -> (count: int) {
	count = 1
	for d in shape {
		count *= d
	}
	return count
}

@(private = "file")
validate_dimensions :: proc(shape: []int) -> (err: GridError) {
	if len(shape) < 1 || len(shape) > MAX_ALLOWED_DIMENSIONS {
		return .Invalid_Dimension
	}
	for d in shape {
		if d <= 0 {
			return .Invalid_Shape
		}
	}
	return .None
}

@(private = "file")
validate_spacing :: proc(spacing: []f64) -> (err: GridError) {
	if len(spacing) < 1 || len(spacing) > MAX_ALLOWED_DIMENSIONS {
		return .Invalid_Spacing
	}
	for s in spacing {
		if s <= 0.0 || s > INF {
			return .Invalid_Spacing
		}
	}
	return .None
}

// Multi-index of a flat node index.
coords_of :: #force_inline proc(g: ^Grid, i: int) -> (c: [MAX_ALLOWED_DIMENSIONS]int) {
	c[0] = i / g.stride[0]
	r := i - c[0] * g.stride[0]
	c[1] = r / g.stride[1]
	c[2] = r - c[1] * g.stride[1]
	return
}

// Flat node index of a multi-index.
index_of :: #force_inline proc(g: ^Grid, coordinate: [MAX_ALLOWED_DIMENSIONS]int) -> int {
	return coordinate[0] * g.stride[0] + coordinate[1] * g.stride[1] + coordinate[2] * g.stride[2]
}

// Check that a slowness field is admissible: s >= 0 everywhere, +inf allowed.
validate_slowness :: proc(g: ^Grid, slowness: []f64) -> GridError {
	if len(slowness) != g.count {
		return .Invalid_Argument
	}

	for s in slowness {
		if !(s >= 0) {
			return .Invalid_Slowness
		}
	}

	return .None
}

make_grid :: proc(shape: []int, spacing: []f64) -> (g: Grid, err: GridError) {
	err = validate_dimensions(shape)
	if err != .None {
		return {}, err
	}
	err = validate_spacing(spacing)
	if err != .None {
		return {}, err
	}

	if len(spacing) != len(shape) {
		return {}, .Invalid_Spacing
	}

	// unused trailing dimensions have a single node
	g.shape = 1
	g.spacing = 1
	for d in 0 ..< len(shape) {
		g.shape[d] = shape[d]
		g.spacing[d] = spacing[d]
	}

	g.ndim = len(shape)

	g.stride = make_stride_from_shape(g.shape)
	g.count = make_count_from_shape(g.shape)

	return g, .None
}
