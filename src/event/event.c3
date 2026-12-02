module pollx::event;

import pollx::sys::raw_event @public;
import pollx::token;

struct Event {
    raw_event::RawEvent inner;
}

<*
 Return the user-supplied token associated with this readiness event.
 @return `Token associated with the event.`
*>
fn Token Event.token(&self) {
    return self.inner.token();
}

<*
 Return whether the event reports read readiness. A nonblocking read may still return
 WOULD_BLOCK.
 @return `True when the described condition holds.`
*>
fn bool Event.is_readable(&self) {
    return self.inner.is_readable();
}

<*
 Return whether the event reports write readiness. A nonblocking write may still return
 WOULD_BLOCK.
 @return `True when the described condition holds.`
*>
fn bool Event.is_writable(&self) {
    return self.inner.is_writable();
}

<*
 Return whether the backend reported an error condition on the source.
 @return `True when the described condition holds.`
*>
fn bool Event.is_error(&self) {
    return self.inner.is_error();
}

<*
 Return whether the event reports closure of the read side. Pending bytes may still need to be
 drained.
 @return `True when the described condition holds.`
*>
fn bool Event.is_read_closed(&self) {
    return self.inner.is_read_closed();
}

<*
 Return whether the event reports closure or an error affecting the write side.
 @return `True when the described condition holds.`
*>
fn bool Event.is_write_closed(&self) {
    return self.inner.is_write_closed();
}

<*
 Return whether the event reports priority or urgent-data readiness.
 @return `True when the described condition holds.`
*>
fn bool Event.is_priority(&self) {
    return self.inner.is_priority();
}

<*
 Return whether the event reports asynchronous I/O completion. The Linux epoll backend
 currently returns false.
 @return `True when the described condition holds.`
*>
fn bool Event.is_aio(&self) {
    return self.inner.is_aio();
}

<*
 Return whether the event reports list I/O completion. The Linux epoll backend currently
 returns false.
 @return `True when the described condition holds.`
*>
fn bool Event.is_lio(&self) {
    return self.inner.is_lio();
}
