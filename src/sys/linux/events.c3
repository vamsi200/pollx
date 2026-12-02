module pollx::sys::raw_events @private;

import pollx::sys::raw_event @public;

struct RawEvents {
    raw_event::RawEvent[] events;
    usz count;
}

<*
 Return the logical number of initialized native events.
 @return `Number of currently stored events.`
*>
fn usz RawEvents.len(&self) {
    return self.count;
}

<*
 Return whether the logical event count is zero.
 @return `True when no events or flags are present.`
*>
fn bool RawEvents.is_empty(&self) {
    return self.count == 0;
}

<*
 Return the number of native event slots allocated for polling.
 @return `Maximum number of events that can be stored.`
*>
fn usz RawEvents.capacity(&self) {
    return self.events.len;
}

<*
 Reset the logical event count without freeing the allocation.
*>
fn void RawEvents.clear(&self) {
    self.count = 0;
}

<*
 Borrow the native event at index, or return null if index is outside the logical count.
 @param index : `Zero-based index into the current event collection.`
 @return `Pointer to the native event, or null if out of bounds.`
*>
fn raw_event::RawEvent* RawEvents.get(&self, usz index) {
    if (index >= self.count) return null;
    return &self.events[index];
}

<*
 Return a pointer to the native event buffer for the polling syscall.
 @return `Pointer to the native storage.`
*>
fn raw_event::RawEvent* RawEvents.ptr(&self) {
    return self.events.ptr;
}

<*
 Set the logical event count after a successful poll. The count must not exceed the allocated
 capacity.
 @param count : `Number of initialized events.`
*>
fn void RawEvents.set_len(&self, usz count) {
    assert(count <= self.capacity());
    self.count = count;
}

<*
 Release native event storage with the original allocator and reset the count.
 @param allocator : `The same allocator used to allocate the native event storage.`
*>
fn void RawEvents.free(&self, Allocator allocator) {
    if (self.events.ptr != null) mem::alloc::free(allocator, self.events);
    self.events = { };
    self.count = 0;
}

<*
 Allocate native event storage for the requested capacity. The logical event count starts at
 zero.
 @param allocator : `Allocator used for event storage.`
 @param capacity : `Number of event slots to allocate.`
 @return `Allocated native event storage.`
*>
fn RawEvents init(Allocator allocator, usz capacity) {
    assert(capacity <= (usz)int::max, "Event capacity exceeds native limit");
    if (capacity == 0) return {};

    return {
        .events = alloc::alloc_array(allocator, raw_event::RawEvent, (sz)capacity),
        .count = 0,
    };
}
