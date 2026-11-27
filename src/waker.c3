module pollx;

import pollx::sys;
import token;

struct Waker {
    sys::Waker inner;
}

fn Waker? init(Registry* registry, Token token) {
    return {
        .inner = sys::init(&registry.selector, token)!,
    };
}

fn void? Waker.wake(&self) {
    self.inner.wake()!;
}

fn void Waker.close(&self) {
    self.inner.close();
}
