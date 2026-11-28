module pollx::io_source <Type>;

import pollx;
import pollx::sys;
import token;
import interest;

faultdef
    SOURCE_ALREADY_REGISTERED, SOURCE_NOT_REGISTERED, SOURCE_DIFFERENT_REGISTRY;

struct IoSource {
    sys::IoSourceState state;
    Type inner;
    usz selector_id;
}

fn IoSource io_source_init(Type inner) {
    return {
        .state = { },
        .inner = inner,
        .selector_id = 0,
    };
}

fn Type* IoSource.get(&self) => &self.inner;

fn int IoSource.fd(&self) => self.inner.fd();

// would be useful in future
macro IoSource.@io(&self, #operation) {
    return #operation;
}

fn void? IoSource.register(&self, Registry* registry, Token token, Interest interests) {
    if (self.selector_id != 0) return SOURCE_ALREADY_REGISTERED~;

    self.state.register(registry, token, interests, self.fd())!;
    self.selector_id = registry.selector.id;
}

fn void? IoSource.reregister(&self, Registry* registry, Token token, Interest interests) {
    self.check_association(registry)!;
    self.state.reregister(registry, token, interests, self.fd())!;
}

fn void? IoSource.deregister(&self, Registry* registry) {
    self.check_association(registry)!;
    self.state.deregister(registry, self.fd())!;
    self.selector_id = 0;
}

fn void? IoSource.check_association(&self, Registry* registry) {
    if (self.selector_id == 0) return SOURCE_NOT_REGISTERED~;
    if (self.selector_id != registry.selector.id) return SOURCE_DIFFERENT_REGISTRY~;
}
