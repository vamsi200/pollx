module pollx_waker_example;

import std::io;
import pollx::poll;
import pollx::events;
import pollx::event;
import pollx::waker;
import pollx::token;

alias WorkerFn = fn void*(void* arg);

extern fn int pthread_create(ulong* thread, void* attributes, WorkerFn callback, void* arg);
extern fn int pthread_join(ulong thread, void** result);

struct WorkerContext {
    Waker* waker;
    fault error;
}

fn void* worker(void* arg) {
    WorkerContext* context = (WorkerContext*)arg;

    if (catch err = context.waker.wake()) {
        context.error = err;
    }

    return null;
}

fn void main() {
    LibcAllocator allocator;

    Poll poll = poll::init()!!;
    defer poll.close();

    Events events = events::init(&allocator, 16);
    defer events.free(&allocator);

    Token token = { .id = 1 };
    Waker waker = waker::init(poll.registry(), token)!!;
    defer waker.close();

    WorkerContext context = { .waker = &waker };
    ulong thread;

    if (pthread_create(&thread, null, &worker, &context) != 0) {
        io::printn("Could not start worker");
        return;
    }

    fault poll_error;
    while (true) {
        if (catch err = poll.poll(&events, 3_000_000_000)) {
            if (err == io::INTERRUPTED) continue;
            poll_error = err;
        }
        break;
    }

    if (pthread_join(thread, null) != 0) {
        unreachable("Could not join worker");
    }

    if (poll_error || context.error) {
        io::printfn("Poll error: %s, wake error: %s", poll_error, context.error);
        return;
    }

    for (usz i = 0; i < events.len(); i++) {
        Event ev = events.get(i)!!;
        if (ev.token().id == token.id && ev.is_readable()) {
            io::printn("Woken by worker thread");
            return;
        }
    }

    io::printn("Timed out waiting for the worker");
}