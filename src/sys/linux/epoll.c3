module pollx::sys::selector;

import std::atomic;
import std::os::linux;
import std::net::os;
import std::io;
import libc;
import pollx::token;
import pollx::interest;
import pollx::sys::raw_event;
import pollx::sys::raw_events;

const O_CLOEXEC    = 0x80000;
const uint EPOLLET = 1u << 31;

faultdef
    EPOLL_CREATE_FAILED, EPOLL_WAIT_FAILED, INVALID_EVENT_CAPACITY, EPOLL_CTL_FAILED;

usz next_id @private = 1;

struct Selector {
    usz id;
    int poll_fd; // actual epoll instance to Linux
}

<*
 Create a close-on-exec epoll descriptor and assign a unique selector identity.
 @return `Owning selector or an epoll creation fault.`
*>
fn Selector? init() {
    // create a new epoll instance
    int ep = linux::epoll_create1(O_CLOEXEC);

    if (ep == -1) return EPOLL_CREATE_FAILED~;

    return {
        .id = atomic::fetch_add(&next_id, (usz)1, RELAXED),
        .poll_fd = ep,
    };
}

<*
 Close and invalidate this epoll descriptor. Registered descriptors are not owned by the
 selector.
*>
fn void Selector.close(&self) {
    if (self.poll_fd != -1) {
        libc::close(self.poll_fd);
        self.poll_fd = -1;
    }
}

<*
 Clear the event buffer and wait for readiness. Negative timeout_ns means an indefinite wait;
 zero is nonblocking. Positive timeouts round up to milliseconds and clamp to int::max. Reject
 invalid event capacity and propagate interruption separately from other epoll_wait failures.
 @param events : `Event collection to populate with ready sources.`
 @param timeout_ns : `Wait duration in nanoseconds; a negative value means an indefinite wait.`
*>
fn void? Selector.select(&self, raw_events::RawEvents* events, long timeout_ns) {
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

    int n = linux::epoll_wait(
        self.poll_fd,
        (void*)events.ptr(),
        (int)capacity,
        timeout
    );

    if (n == -1) {
        fault err = os::socket_error();

        if (err == io::INTERRUPTED) {
            return err~;
        }

        return EPOLL_WAIT_FAILED~;
    }

    events.set_len((usz)n);
}

<*
 Translate supported interest flags to edge-triggered epoll flags. Read interest also monitors
 peer read-side closure; AIO and LIO have no mapping.
 @param interests : `Readiness interests to register.`
*>
fn uint interests_to_epoll(Interest interests) {
    uint l = EPOLLET;

    if (interests.is_readable()) l = l | linux::EPOLLIN | linux::EPOLLRDHUP;
    if (interests.is_writable()) l |= linux::EPOLLOUT;
    if (interests.is_priority()) l |= linux::EPOLLPRI;

    return l;
}

<*
 Add the native descriptor to epoll with the requested token and interest mask.
 @param fd : `Borrowed native file descriptor.`
 @param token : `Caller-defined token returned with readiness events.`
 @param interests : `Readiness interests to register.`
*>
fn void? Selector.register(&self, int fd, Token token, Interest interests) {
    raw_event::RawEvent ev = {
        .events = interests_to_epoll(interests),
        .data = (ulong)token.id,
    };

    if (linux::epoll_ctl(self.poll_fd, linux::EPOLL_CTL_ADD, fd, (void*)&ev) == -1) {
        return EPOLL_CTL_FAILED~;
    }
}

<*
 Replace the native epoll registration with the supplied token and interest mask.
 @param fd : `Borrowed native file descriptor.`
 @param token : `Caller-defined token returned with readiness events.`
 @param interests : `Readiness interests to register.`
*>
fn void? Selector.reregister(&self, int fd, Token token, Interest interests) {
    raw_event::RawEvent ev = {
        .events = interests_to_epoll(interests),
        .data = (ulong)token.id,
    };

    if (linux::epoll_ctl(self.poll_fd, linux::EPOLL_CTL_MOD, fd, (void*)&ev) == -1) {
        return EPOLL_CTL_FAILED~;
    }
}

<*
 Remove the native descriptor from epoll without closing it.
 @param fd : `Borrowed native file descriptor.`
*>
fn void? Selector.deregister(&self, int fd) {
    if (linux::epoll_ctl(self.poll_fd, linux::EPOLL_CTL_DEL, fd, null) == -1) {
        return EPOLL_CTL_FAILED~;
    }
}
