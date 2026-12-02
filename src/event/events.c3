module pollx::events;

import pollx::event;
import pollx::sys::raw_event @public;
import pollx::sys::raw_events @public;

faultdef EVENT_INDEX_OUT_OF_BOUNDS;

struct Events {
    raw_events::RawEvents inner;
}

<*
 Allocate a reusable event collection with the requested capacity. The same allocator must be
 supplied to free(). A zero-capacity buffer cannot be passed to poll().
 @param allocator : `Allocator used for event storage.`
 @param capacity : `Number of event slots to allocate.`
 @return `Allocated event collection.`
*>
fn Events init(Allocator allocator, usz capacity) {
    return {
        .inner = raw_events::init(allocator, capacity),
    };
}

<*
 Return the number of readiness events currently stored in the collection.
 @return `Number of currently stored events.`
*>
fn usz Events.len(&self) {
    return self.inner.len();
}

<*
 Return whether the current collection contains no readiness events.
 @return `True when no events or flags are present.`
*>
fn bool Events.is_empty(&self) {
    return self.inner.is_empty();
}

<*
 Return the maximum number of events the collection can hold in a single poll.
 @return `Maximum number of events that can be stored.`
*>
fn usz Events.capacity(&self) {
    return self.inner.capacity();
}

<*
 Discard the current events while retaining the allocated storage.
*>
fn void Events.clear(&self) {
    self.inner.clear();
}

<*
 Return a copy of the event at `index`, or
 `EVENT_INDEX_OUT_OF_BOUNDS~` if the index is outside
 the collection.
 @param index : `Zero-based index into the current event collection.`
 @return `Copy of the requested event, or an index fault.`
*>
fn Event? Events.get(&self, usz index) {
    raw_event::RawEvent* ev = self.inner.get(index);

    if (ev == null) {
        return EVENT_INDEX_OUT_OF_BOUNDS~;
    }

    return {
        .inner = *ev,
    };
}

<*
 Release the event storage using the allocator originally supplied to init(). Reset the
 collection to an empty state.
 @param allocator : `The same allocator used to create the collection.`
*>
fn void Events.free(&self, Allocator allocator) {
    self.inner.free(allocator);
}
