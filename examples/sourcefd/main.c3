module pollx_sourcefd_example;

import libc;
import std::io;
import std::net::os;
import pollx::poll;
import pollx::events;
import pollx::event;
import pollx::unix;
import pollx::interest;
import pollx::token;

extern fn int pipe2(int* fds, int flags);

const int PIPE_NONBLOCK = 0x800;
const int PIPE_CLOEXEC = 0x80000;

fn void main() {
    LibcAllocator allocator;
    int[2] fds;

    if (pipe2(&fds[0], PIPE_NONBLOCK | PIPE_CLOEXEC) == -1) {
        io::printfn("pipe2 failed: %s", os::socket_error());
        return;
    }

    defer (void)libc::close(fds[0]);
    defer (void)libc::close(fds[1]);

    poll::Poll poll = poll::init()!!;
    defer poll.close();

    Events events = events::init(&allocator, 16);
    defer events.free(&allocator);

    Registry* registry = poll.registry();
    SourceFd source = { .fd = fds[0] };
    Token token = { .id = 1 };

    registry.register(&source, token, interest::READABLE)!!;
    defer (void)registry.deregister(&source);

    char[] message = "Hello from a native pipe";
    sz written = libc::write(fds[1], message.ptr, message.len);
    if (written != (sz)message.len) {
        io::printn("Pipe write failed");
        return;
    }

    while (true) {
        if (catch err = poll.poll(&events, 1_000_000_000)) {
            if (err == io::INTERRUPTED) continue;
            io::printfn("Poll failed: %s", err);
            return;
        }
        break;
    }

    for (usz i = 0; i < events.len(); i++) {
        Event ev = events.get(i)!!;
        if (ev.token().id != token.id || !ev.is_readable()) continue;

        char[128] buffer;
        while (true) {
            sz n = libc::read(fds[0], &buffer[0], buffer.len);
            if (n > 0) {
                io::printfn("Received: %s", (String)buffer[0:(usz)n]);
                continue;
            }
            if (n == 0) break;

            fault err = os::socket_error();
            if (err == io::INTERRUPTED) continue;
            if (err == io::WOULD_BLOCK) break;
            io::printfn("Pipe read failed: %s", err);
            return;
        }
    }
}
