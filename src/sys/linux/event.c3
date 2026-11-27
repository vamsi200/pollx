module pollx::sys;

import token;
import std::os::linux;

struct Event @packed {
    uint events;
    ulong data;
}

fn Token Event.token(&self) {
    return { .id = (usz)self.data };
}

fn bool Event.is_readable(&self) {
    return (self.events & linux::EPOLLIN) != 0;
}

fn bool Event.is_writable(&self) {
    return (self.events & linux::EPOLLOUT) != 0;
}

fn bool Event.is_error(&self) {
    return (self.events & linux::EPOLLERR) != 0;
}

fn bool Event.is_read_closed(&self) {
    return (self.events & linux::EPOLLHUP) != 0
        || ((self.events & linux::EPOLLIN) != 0 && (self.events & linux::EPOLLRDHUP) != 0);
}

fn bool Event.is_write_closed(&self) {
    return (self.events & linux::EPOLLHUP) != 0
        || ((self.events & linux::EPOLLOUT) != 0 && (self.events & linux::EPOLLERR) != 0)
        || self.events == linux::EPOLLERR;
}

fn bool Event.is_priority(&self) {
    return (self.events & linux::EPOLLPRI) != 0;
}

fn bool Event.is_aio(&self) {
    return false;
}

fn bool Event.is_lio(&self) {
    return false;
}