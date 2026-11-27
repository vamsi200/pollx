module pollx::event;

import pollx::sys;
import token;

struct Event {
    sys::Event inner;
}

fn Token Event.token(&self) {
    return self.inner.token();
}

fn bool Event.is_readable(&self) {
    return self.inner.is_readable();
}

fn bool Event.is_writable(&self) {
    return self.inner.is_writable();
}

fn bool Event.is_error(&self) {
    return self.inner.is_error();
}

fn bool Event.is_read_closed(&self) {
    return self.inner.is_read_closed();
}

fn bool Event.is_write_closed(&self) {
    return self.inner.is_write_closed();
}

fn bool Event.is_priority(&self) {
    return self.inner.is_priority();
}

fn bool Event.is_aio(&self) {
    return self.inner.is_aio();
}

fn bool Event.is_lio(&self) {
    return self.inner.is_lio();
}
