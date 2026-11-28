module echo_uds;

import std::io;
import pollx::poll;
import pollx::event;
import pollx::events;
import pollx::net::unix_address;
import pollx::net::unix_listener;
import pollx::net::unix_stream;
import pollx::token;
import pollx::interest;

fn void main(String[] args) {
    LibcAllocator allocator;

    Poll poll = poll::init()!!;
    defer poll.close();

    Registry* registry = poll.registry();

    Events events = events::init(&allocator, 128);
    defer events.free(&allocator);

    UnixAddress address = unix_address::from_path("/tmp/pollx-testy.sock")!!;

    UnixListener listener = unix_listener::bind_at(address)!!;
    defer (void)listener.close();

    Token token = { .id = 1 };

    registry.register(&listener, token, interest::READABLE)!!;
    defer (void)registry.deregister(&listener);

    io::printn("Unix Stream Server");
    io::printn("Listening on /tmp/pollx-testy.sock");

    while (true) {
        if (catch err = poll.poll(&events, -1)) {
            if (err == io::INTERRUPTED) continue;
            unreachable("Polling failed");
        }

        for (usz i = 0; i < events.len(); i++) {
            Event ev = events.get(i)!!;

            if (ev.token().id != token.id) continue;
            if (!ev.is_readable()) continue;

            while (true) {
                UnixStream? stream = listener.accept();

                if (catch err = stream) {
                    if (err == io::WOULD_BLOCK) break;
                    if (err == io::INTERRUPTED) continue;

                    io::printfn("Accept failed: %s", err);
                    break;
                }

                io::printfn("Accepted: fd=%d", stream.fd());
                (void)stream.close();
            }
        }
    }
}
