module pollx::unix;

import pollx::poll;
import pollx::sys::selector @public;
import pollx::source;
import pollx::token;
import pollx::interest;

struct SourceFd (Source) {
    int fd;
}

<*
 Register the borrowed descriptor with the supplied registry, token and interest mask.
 SourceFd does not own the descriptor.
 @param registry : `Registry associated with the target poller.`
 @param token : `Caller-defined token returned with readiness events.`
 @param interests : `Readiness interests to register.`
*>
fn void? SourceFd.register(
    &self,
    Registry* registry,
    Token token,
    Interest interests
) @dynamic {
    registry.selector.register(self.fd, token, interests)!;
}

<*
 Modify the borrowed descriptor registration with the supplied token and interests.
 @param registry : `Registry associated with the target poller.`
 @param token : `Caller-defined token returned with readiness events.`
 @param interests : `Readiness interests to register.`
*>
fn void? SourceFd.reregister(
    &self,
    Registry* registry,
    Token token,
    Interest interests
) @dynamic {
    registry.selector.reregister(self.fd, token, interests)!;
}

<*
 Remove the borrowed descriptor registration without closing the descriptor.
 @param registry : `Registry associated with the target poller.`
*>
fn void? SourceFd.deregister(
    &self,
    Registry* registry
) @dynamic {
    registry.selector.deregister(self.fd)!;
}
