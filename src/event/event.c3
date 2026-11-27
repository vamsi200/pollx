module pollx::event;

import pollx::sys;

faultdef EVENT_INDEX_OUT_OF_BOUNDS;

struct Events {
    sys::Events inner;
}

fn Events events_init(Allocator allocator, usz capacity) {
    return {
        .inner = sys::events_init(allocator, capacity),
    };
}

fn usz Events.len(&self) {
    return self.inner.len();
}

fn bool Events.is_empty(&self) {
    return self.inner.is_empty();
}

fn usz Events.capacity(&self) {
    return self.inner.capacity();
}

fn void Events.clear(&self) {
    self.inner.clear();
}

fn Event? Events.get(&self, usz index) {
    sys::Event* ev = self.inner.get(index);

    if (ev == null) {
        return EVENT_INDEX_OUT_OF_BOUNDS~;
    }

    return {
        .inner = *ev,
    };
}

fn void Events.free(&self, Allocator allocator) {
    self.inner.free(allocator);
}
