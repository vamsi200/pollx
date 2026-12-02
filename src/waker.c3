module pollx::waker;

import pollx::poll;
import pollx::sys::raw_waker @public;
import pollx::token;

faultdef WAKER_CREATE_FAILED, WAKER_WRITE_FAILED, WAKER_READ_FAILED;

struct Waker {
    raw_waker::RawWaker inner;
}

<*
 Create a readiness source that can wake the supplied registry using token. The caller must
 close the returned waker.
 @param registry : `Registry associated with the target poller.`
 @param token : `Caller-defined token returned with readiness events.`
 @return `Owning waker or a creation/registration fault.`
*>
fn Waker? init(Registry* registry, Token token) {
    return {
        .inner = raw_waker::init(&registry.selector, token)!,
    };
}

<*
 Request a wakeup, causing a readable readiness notification. Multiple pending wake requests
 may coalesce. May be called from another thread while the waker remains alive.
*>
fn void? Waker.wake(&self) {
    self.inner.wake()!;
}

<*
 Release the wakeup descriptor. Ensure no other thread is still using the waker before closing
 it.
*>
fn void Waker.close(&self) {
    self.inner.close();
}
