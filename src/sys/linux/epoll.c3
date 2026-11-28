module pollx::sys;

import std::atomic;
import std::os::linux;
import token;
import interest;
import libc;
import std::net::os;
import std::io;

const O_CLOEXEC    = 0x80000;
const uint EPOLLET = 1u << 31;

faultdef
    EPOLL_CREATE_FAILED, EPOLL_WAIT_FAILED, INVALID_EVENT_CAPACITY, EPOLL_CTL_FAILED;

usz next_id @private = 1;

struct Selector {
    usz id;
    int poll_fd; // actual epoll instance to Linux
}

struct Events {
    Event[] events;
    usz count;
}

fn Selector? new() {
    // create a new epoll instance
    int ep = linux::epoll_create1(O_CLOEXEC);

    if (ep == -1) return EPOLL_CREATE_FAILED~;

    return {
        .id = atomic::fetch_add(&next_id, (usz)1, RELAXED),
        .poll_fd = ep,
    };
}

fn void Selector.close(&self) {
    if (self.poll_fd != -1) {
        libc::close(self.poll_fd);
        self.poll_fd = -1;
    }
}

fn void? Selector.select(&self, Events* events, long timeout_ns) {
    int timeout = -1;

    if (timeout_ns >= 0) {
        long ms = timeout_ns / 1_000_000;

        if (timeout_ns % 1_000_000 != 0) {
            ms++;
        }

        timeout = ms > int::max ? int::max : (int)ms;
    }

    events.clear();

    usz capacity = events.capacity();

    if (capacity == 0 || capacity > (usz)int::max) {
        return INVALID_EVENT_CAPACITY~;
    }

    int n = linux::epoll_wait(self.poll_fd, (void*)events.ptr(), (int)capacity, timeout);

    if (n == -1) {
        fault err = os::socket_error();

        if (err == io::INTERRUPTED) {
            return err~;
        }

        return EPOLL_WAIT_FAILED~;
    }

    events.set_len((usz)n);
}

fn uint interests_to_epoll(Interest interests) {
    uint l = EPOLLET;

    if (interests.is_readable()) l = l | linux::EPOLLIN | linux::EPOLLRDHUP;
    if (interests.is_writable()) l |= linux::EPOLLOUT;
    if (interests.is_priority()) l |= linux::EPOLLPRI;

    return l;
}

fn void? Selector.register(&self, int fd, Token token, Interest interests) {
    Event ev = {
        .events = interests_to_epoll(interests),
        .data = (ulong)token.id,
    };

    if (linux::epoll_ctl(self.poll_fd, linux::EPOLL_CTL_ADD, fd, (void*)&ev) == -1) {
        return EPOLL_CTL_FAILED~;
    }
}

fn void? Selector.reregister(&self, int fd, Token token, Interest interests) {
    Event ev = {
        .events = interests_to_epoll(interests),
        .data = (ulong)token.id,
    };

    if (linux::epoll_ctl(self.poll_fd, linux::EPOLL_CTL_MOD, fd, (void*)&ev) == -1) {
        return EPOLL_CTL_FAILED~;
    }
}

fn void? Selector.deregister(&self, int fd) {
    if (linux::epoll_ctl(self.poll_fd, linux::EPOLL_CTL_DEL, fd, null) == -1) {
        return EPOLL_CTL_FAILED~;
    }
}

fn Events events_init(Allocator allocator, usz capacity) {
    return {
        .events = alloc::alloc_array(allocator, Event, (sz)capacity),
        .count = 0,
    };
}

fn usz Events.len(&self) {
    return self.count;
}

fn bool Events.is_empty(&self) {
    return self.count == 0;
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

fn Event* Events.ptr(&self) {
    return self.events.ptr;
}

fn void Events.set_len(&self, usz count) {
    assert(count <= self.capacity());
    self.count = count;
}

fn void Events.free(&self, Allocator allocator) {
    mem::alloc::free(allocator, self.events);
    self.events = { };
    self.count = 0;
}
