module pollx::sys::raw_event @private;

import std::os::linux;
import pollx::token;

struct RawEvent @packed {
    uint events;
    ulong data;
}

<*
 Return the user-supplied token associated with this readiness event.
 @return `Token associated with the event.`
*>
fn Token RawEvent.token(&self) {
    return { .id = (usz)self.data };
}

<*
 Return whether the event reports read readiness. A nonblocking read may still return
 WOULD_BLOCK.
 @return `True when the described condition holds.`
*>
fn bool RawEvent.is_readable(&self) {
    return (self.events & linux::EPOLLIN) != 0;
}

<*
 Return whether the event reports write readiness. A nonblocking write may still return
 WOULD_BLOCK.
 @return `True when the described condition holds.`
*>
fn bool RawEvent.is_writable(&self) {
    return (self.events & linux::EPOLLOUT) != 0;
}

<*
 Return whether the backend reported an error condition on the source.
 @return `True when the described condition holds.`
*>
fn bool RawEvent.is_error(&self) {
    return (self.events & linux::EPOLLERR) != 0;
}

<*
 Return whether the event reports closure of the read side. Pending bytes may still need to be
 drained.
 @return `True when the described condition holds.`
*>
fn bool RawEvent.is_read_closed(&self) {
    return (self.events & linux::EPOLLHUP) != 0
        || ((self.events & linux::EPOLLIN) != 0 && (self.events & linux::EPOLLRDHUP) != 0);
}

<*
 Return whether the event reports closure or an error affecting the write side.
 @return `True when the described condition holds.`
*>
fn bool RawEvent.is_write_closed(&self) {
    return (self.events & linux::EPOLLHUP) != 0
        || ((self.events & linux::EPOLLOUT) != 0 && (self.events & linux::EPOLLERR) != 0)
        || self.events == linux::EPOLLERR;
}

<*
 Return whether the event reports priority or urgent-data readiness.
 @return `True when the described condition holds.`
*>
fn bool RawEvent.is_priority(&self) {
    return (self.events & linux::EPOLLPRI) != 0;
}

<*
 Return whether the event reports asynchronous I/O completion. The Linux epoll backend
 currently returns false.
 @return `True when the described condition holds.`
*>
fn bool RawEvent.is_aio(&self) {
    return false;
}

<*
 Return whether the event reports list I/O completion. The Linux epoll backend currently
 returns false.
 @return `True when the described condition holds.`
*>
fn bool RawEvent.is_lio(&self) {
    return false;
}
