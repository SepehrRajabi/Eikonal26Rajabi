package eikonal

import "base:runtime"

HeapError :: enum i32 {
	None          = 0,
	Out_Of_Memory = 1,
}

@(private)
HeapItem :: struct {
	key:  f64,
	node: int,
}

// Index_Heap is a binary min-heap of grid node indices ordered by an
// external key array (the current arrival times). It supports decrease-key
// in O(log n) through a position table, which is exactly what the fast
// marching method and Dijkstra's algorithm need for their narrow band.
//
// Every item carries a copy of its key, so that sifting only reads memory of the heap
// itself. The copy is refreshed by heap_push_or_decrease, which therefore has to be
// called whenever the key of a queued node has decreased.
IndexHeap :: struct {
	items:     [dynamic]HeapItem, // in heap order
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

	heap.items, err = make([dynamic]HeapItem, 0, 64, allocator)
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
left_child :: #force_inline proc(i: int) -> int {
	return 2 * i + 1
}

@(private = "file")
right_child :: #force_inline proc(i: int) -> int {
	return 2 * i + 2
}

@(private = "file")
parent :: #force_inline proc(i: int) -> int {
	return (i - 1) / 2
}

@(private = "file")
heap_swap :: #force_inline proc(h: ^IndexHeap, i, j: int) {
	new_i, new_j := h.items[i], h.items[j]
	h.items[i], h.items[j] = new_j, new_i
	h.positions[new_j.node] = i
	h.positions[new_i.node] = j
}

@(private = "file")
sift_down :: proc(h: ^IndexHeap, slot: int) {
	n := len(h.items)
	i := slot
	for {
		left_child_idx := left_child(i)
		if left_child_idx >= n {
			break
		}

		smallest := left_child_idx

		right_child_idx := right_child(i)
		if right_child_idx < n && h.items[right_child_idx].key < h.items[smallest].key {
			smallest = right_child_idx
		}

		if h.items[smallest].key >= h.items[i].key {
			break
		}

		heap_swap(h, i, smallest)
		i = smallest
	}
}

@(private = "file")
bubble_up :: proc(h: ^IndexHeap, slot: int) {
	i := slot

	for i > 0 {
		parent_idx := parent(i)
		if h.items[i].key >= h.items[parent_idx].key {
			break
		}

		heap_swap(h, i, parent_idx)
		i = parent_idx
	}
}

// Remove and return the node with the smallest key. The heap must be non-empty.
heap_pop :: proc(h: ^IndexHeap) -> int {
	top := h.items[0].node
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
	if slot := h.positions[node]; slot >= 0 {
		h.items[slot].key = h.key[node]
		bubble_up(h, slot)
		return .None
	}

	if _, err := append(&h.items, HeapItem{h.key[node], node}); err != nil {
		return .Out_Of_Memory
	}

	h.positions[node] = len(h.items) - 1
	bubble_up(h, len(h.items) - 1)

	return .None
}
