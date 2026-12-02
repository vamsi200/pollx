module pollx::poll;

import pollx::events;
import pollx::source;
import pollx::sys::selector @public;
import pollx::token;
import pollx::interest;

faultdef EPOLL_CREATE_FAILED, EPOLL_WAIT_FAILED, INVALID_EVENT_CAPACITY, EPOLL_CTL_FAILED;

struct Poll {
    Registry reg;
}

struct Registry {
    selector::Selector selector;
}

<*
 Create a poller backed by a new Linux epoll instance.
 @return `Owning poller or a selector creation fault.`
*>
fn Poll? init() {
    return {
        .reg = {
            .selector = selector::init()!,
        },
    };
}

<*
 Wait for readiness notifications, replacing the previous contents of the event buffer. A
 negative timeout waits indefinitely; zero checks immediately. Positive nanosecond values
 round up to milliseconds and clamp to the native maximum. An interrupted wait returns
 io::INTERRUPTED.
 @param events : `Reusable event collection; previous contents are discarded.`
 @param timeout_ns : `Wait duration in nanoseconds; a negative value means an indefinite wait.`
*>
fn void? Poll.poll(&self, events::Events* events, long timeout_ns) {
    self.reg.selector.select(&events.inner, timeout_ns)!;
}

<*
 Borrow the registry associated with this poller. The pointer is valid only while the poller
 remains alive and at a stable address.
 @return `Borrowed registry pointer.`
*>
fn Registry* Poll.registry(&self) {
    return &self.reg;
}

<*
 Close the underlying selector. Registered sources remain owned by their callers.
*>
fn void Poll.close(&self) {
    self.reg.selector.close();
}

<*
 Associate a source with this registry, a caller-defined token, and the requested readiness
 interests. Registrations use edge-triggered readiness on Linux.
 @param source : `I/O source to register, modify or remove.`
 @param token : `Caller-defined token returned with readiness events.`
 @param interests : `Readiness interests to register.`
*>
fn void? Registry.register(
    &self,
    Source source,
    Token token,
    Interest interests
) => source.register((void*)self, token, interests)!;

<*
 Change the token or readiness interests of a source already registered with this registry.
 @param source : `I/O source to register, modify or remove.`
 @param token : `Caller-defined token returned with readiness events.`
 @param interests : `Readiness interests to register.`
*>
fn void? Registry.reregister(
    &self,
    Source source,
    Token token,
    Interest interests
) => source.reregister((void*)self, token, interests)!;

<*
 Remove the source registration without closing the underlying descriptor.
 @param source : `I/O source to register, modify or remove.`
*>
fn void? Registry.deregister(&self, Source source) => source.deregister((void*)self)!;
