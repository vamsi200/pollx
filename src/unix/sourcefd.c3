module pollx::unix;

import pollx;
import pollx::event;
import token;
import interest;

struct SourceFd (Source) {
    int fd;
}

fn void? SourceFd.register(
    &self,
    Registry* registry,
    Token token,
    Interest interests
) @dynamic {
    registry.selector.register(self.fd, token, interests)!;
}

fn void? SourceFd.reregister(
    &self,
    Registry* registry,
    Token token,
    Interest interests
) @dynamic {
    registry.selector.reregister(self.fd, token, interests)!;
}

fn void? SourceFd.deregister(
    &self,
    Registry* registry
) @dynamic {
    registry.selector.deregister(self.fd)!;
}
