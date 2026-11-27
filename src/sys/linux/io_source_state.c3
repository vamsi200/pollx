module pollx::sys;

import pollx;
import token;
import interest;

typedef IoSourceState = char;

fn void? IoSourceState.register(
    &self,
    Registry* registry,
    Token token,
    Interest interests,
    int fd
) => registry.selector.register(fd, token, interests);

fn void? IoSourceState.reregister(
    &self,
    Registry* registry,
    Token token,
    Interest interests,
    int fd
) => registry.selector.reregister(fd, token, interests);

fn void? IoSourceState.deregister(
    &self,
    Registry* registry,
    int fd
) => registry.selector.deregister(fd);
