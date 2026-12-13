package eikonal

import "base:runtime"

HeapError :: enum i32 {
	None          = 0,
	Out_Of_Memory = 1,
}

// Index_Heap is a binary min-heap of grid node indices ordered by an
// external key array (the current arrival times). It supports decrease-key
// in O(log n) through a position table, which is exactly what the fast
// marching method and Dijkstra's algorithm need for their narrow band.
IndexHeap :: struct {
	items:     [dynamic]int, // heap-ordered node indices
	positions: []int, // pos[node] = slot in items, or -1 if absent
	key:       []f64, // keys, indexed by node
}


heap_init :: proc(
	key: []f64,
	allocator := context.allocator,
) -> (
	heap: IndexHeap,
	error: HeapError,
) {
	err: runtime.Allocator_Error
	heap.key = key

	heap.positions, err = make([]int, len(key), allocator)
	if err != nil {
		return {}, .Out_Of_Memory
	}

	for &p in heap.positions {
		p = -1
	}

	heap.items, err = make([dynamic]int, 0, 64, allocator)
	if err != nil {
		delete(heap.positions, allocator)
		return {}, .Out_Of_Memory
	}

	return heap, .None
}

heap_destroy :: proc(heap: ^IndexHeap, allocator := context.allocator) {
	delete(heap.items)
	delete(heap.positions, allocator)

	heap^ = {}
}

heap_len :: #force_inline proc(heap: ^IndexHeap) -> int {
	return len(heap.items)
}

heap_contains :: #force_inline proc(heap: ^IndexHeap, node: int) -> bool {
	return heap.positions[node] != -1
}

@(private = "file")
left_child_offset :: #force_inline proc(i: int) -> int {
	return 2 * i + 1
}

@(private = "file")
left_child :: #force_inline proc(heap: ^IndexHeap, i: int) -> int {
	return heap.positions[left_child_offset(i)]
}

@(private = "file")
right_child_offset :: #force_inline proc(i: int) -> int {
	return 2 * i + 2
}

@(private = "file")
right_child :: #force_inline proc(heap: ^IndexHeap, i: int) -> int {
	return heap.positions[right_child_offset(i)]
}

@(private = "file")
parent_offset :: #force_inline proc(i: int) -> int {
	return (i - 1) / 2
}

@(private = "file")
parent :: #force_inline proc(heap: ^IndexHeap, i: int) -> int {
	return heap.positions[parent_offset(i)]
}

@(private = "file")
heap_swap :: #force_inline proc(h: ^IndexHeap, i, j: int) {
	new_i, new_j := h.items[i], h.items[j]
	h.items[i], h.items[j] = new_j, new_i
	h.positions[new_j] = i
	h.positions[new_i] = j
}

@(private = "file")
sift_down :: proc(h: ^IndexHeap, slot: int) {
	n := len(h.items)
	i := slot
	for {
		left_child_idx := left_child(h, i)
		if left_child_idx >= n {
			break
		}

		smallest := left_child_idx

		right_child_idx := right_child(h, i)
		if right_child_idx < n && h.key[h.items[right_child_idx]] < h.key[h.items[smallest]] {
			smallest = right_child_idx
		}

		if h.key[h.items[smallest]] >= h.key[h.items[i]] {
			break
		}

		heap_swap(h, i, smallest)
		i = smallest
	}
}

@(private = "file")
bubble_up :: proc(h: ^IndexHeap, slot: int) {
	n := len(h.items)
	i := slot

	for {
		parent_idx := parent(h, i)
		if parent_idx >= n {
			break
		}


		if h.key[h.items[i]] >= h.key[h.items[parent_idx]] {
			break
		}

		heap_swap(h, i, parent_idx)
		i = parent_idx
	}
}

// Remove and return the node with the smallest key. The heap must be non-empty.
heap_pop :: proc(h: ^IndexHeap) -> int {
	top := h.items[0]
	last := len(h.items) - 1
	if last > 0 {
		heap_swap(h, 0, last)
	}
	pop(&h.items)
	h.positions[top] = -1
	if len(h.items) > 0 {
		sift_down(h, 0)
	}
	return top
}

// Insert a node, or restore heap order if its key decreased.
heap_push_or_decrease :: proc(h: ^IndexHeap, node: int) -> HeapError {
	if h.positions[node] >= 0 {
		bubble_up(h, h.positions[node])
		return .None
	}

	if _, err := append(&h.items, node); err != nil {
		return .Out_Of_Memory
	}

	h.positions[node] = len(h.items) - 1
	bubble_up(h, len(h.items) - 1)

	return .None
}
