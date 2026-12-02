module pollx::io_source <Type> @private;

import pollx::source;

import pollx::poll;
import pollx::sys::selector @public;
import pollx::sys @public;
import pollx::token;
import pollx::interest;

struct IoSource {
    sys::IoSourceState state;
    Type inner;
    usz selector_id;
}

<*
 Wrap the supplied inner I/O object with unregistered selector state. The object is stored by
 value. 
 @param inner : `I/O object to store in the source wrapper.`
 @return `Unregistered I/O source wrapper.`
*>
fn IoSource init(Type inner) {
    return {
        .state = { },
        .inner = inner,
        .selector_id = 0,
    };
}

<*
 Borrow a mutable pointer to the wrapped I/O object.
 @return `Mutable pointer to the wrapped object.`
*>
fn Type* IoSource.get(&self) => &self.inner;

<*
 Return the native descriptor exposed by the wrapped I/O object.
 @return `Borrowed native descriptor.`
*>
fn int IoSource.fd(&self) => self.inner.fd();

<*
 Execute the supplied I/O operation and return its result. The current backend performs no
 additional readiness bookkeeping.
*>
macro IoSource.@io(&self, #operation) {
    return #operation;
}

<*
 Register the inner descriptor and record the selector identity only after successful
 registration. Reject an already registered source.
 @param registry : `Registry associated with the target poller.`
 @param token : `Caller-defined token returned with readiness events.`
 @param interests : `Readiness interests to register.`
*>
fn void? IoSource.register(&self, Registry* registry, Token token, Interest interests) {
    if (self.selector_id != 0) return source::SOURCE_ALREADY_REGISTERED~;

    self.state.register(registry, token, interests, self.fd())!;
    self.selector_id = registry.selector.id;
}

<*
 Update the existing registration after verifying the registry association.
 @param registry : `Registry associated with the target poller.`
 @param token : `Caller-defined token returned with readiness events.`
 @param interests : `Readiness interests to register.`
*>
fn void? IoSource.reregister(&self, Registry* registry, Token token, Interest interests) {
    check_association(self, registry)!;
    self.state.reregister(registry, token, interests, self.fd())!;
}

<*
 Remove the existing registration and clear the selector association only after success.
 @param registry : `Registry associated with the target poller.`
*>
fn void? IoSource.deregister(&self, Registry* registry) {
    check_association(self, registry)!;
    self.state.deregister(registry, self.fd())!;
    self.selector_id = 0;
}

<*
 Verify that the source is registered with the supplied registry; return a fault for absent or
 mismatched association.
 @param registry : `Registry associated with the target poller.`
*>
fn void? check_association(IoSource* self, Registry* registry) @private {
    if (self.selector_id == 0) return source::SOURCE_NOT_REGISTERED~;
    if (self.selector_id != registry.selector.id) return source::SOURCE_DIFFERENT_REGISTRY~;
}
