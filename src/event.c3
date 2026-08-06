module event;
import token;
import std::os::linux;

struct Event {
    usz events;
    usz data;
}

fn Token Event.token(&self) {
    return { .id = self.events };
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
        || ((self.events & linux::EPOLLOUT) != 0 && (self.events & linux::EPOLLERR) != 0);
}

fn bool Event.is_priority(&self) {
    return (self.events & linux::EPOLLPRI) != 0;
}

fn bool is_aio(Event ev) {
    return false;
}

fn bool is_lio(Event ev) {
    return false;
}