module pollx;

import pollx::sys;
import pollx::event;
import token;
import interest;

struct Poll {
    Registry reg;
}

struct Registry {
    sys::Selector selector;
}

<*
Creates a new epoll instance
*>
fn Poll? poll_init() {
    return {
        .reg = {
            .selector = sys::new()!,
        },
    };
}

fn void? Poll.poll(&self, event::Events* events, long timeout_ns) {
    self.reg.selector.select(&events.inner, timeout_ns)!;
}

fn Registry* Poll.registry(&self) {
    return &self.reg;
}

fn void Poll.close(&self) {
    self.reg.selector.close();
}

fn void? Registry.register(
    &self,
    Source source,
    Token token,
    Interest interests
) => source.register((void*)self, token, interests)!;

fn void? Registry.reregister(
    &self,
    Source source,
    Token token,
    Interest interests
) => source.reregister((void*)self, token, interests)!;

fn void? Registry.deregister(&self, Source source) => source.deregister((void*)self)!;
