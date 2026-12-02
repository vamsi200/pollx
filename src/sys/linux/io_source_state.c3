module pollx::sys @private;

import pollx::poll;
import pollx::sys::selector @public;
import pollx::token;
import pollx::interest;

typedef IoSourceState = char;

<*
 Register the descriptor with the Linux selector. 
 @param registry : `Registry associated with the target poller.`
 @param token : `Caller-defined token returned with readiness events.`
 @param interests : `Readiness interests to register.`
 @param fd : `Borrowed native file descriptor.`
*>
fn void? IoSourceState.register(
    &self,
    Registry* registry,
    Token token,
    Interest interests,
    int fd
) => registry.selector.register(fd, token, interests);

<*
 Update the native registration using the supplied registry, token and interest mask.
 @param registry : `Registry associated with the target poller.`
 @param token : `Caller-defined token returned with readiness events.`
 @param interests : `Readiness interests to register.`
 @param fd : `Borrowed native file descriptor.`
*>
fn void? IoSourceState.reregister(
    &self,
    Registry* registry,
    Token token,
    Interest interests,
    int fd
) => registry.selector.reregister(fd, token, interests);

<*
 Remove the descriptor from the native selector without closing it.
 @param registry : `Registry associated with the target poller.`
 @param fd : `Borrowed native file descriptor.`
*>
fn void? IoSourceState.deregister(
    &self,
    Registry* registry,
    int fd
) => registry.selector.deregister(fd);
