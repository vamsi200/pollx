module events;
import event;

struct Events {
    Event[] events;
    usz count;
}

fn Events Events.init(&self, Allocator allocator, usz capacity) {
    Events ev;
    ev.events = alloc::alloc_array(allocator, Event, (sz)capacity);
    ev.count = 0;
    return ev;
}

fn usz Events.len(&self) {
    return self.count;
}

fn bool Events.is_empty(&self) {
    if (self.events.len == 0) return true;
    return false;
}

fn usz Events.capacity(&self) {
    return self.events.len;
}

fn void Events.clear(&self) {
    self.count = 0;
}

fn Event* Events.get(&self, usz index) {
    if (index >= self.count) return null;
    return &self.events[index];
}

fn void Events.free(&self, Allocator allocator) {
    mem::alloc::free(allocator, self.events);
    self.events = { };
    self.count = 0;
}
