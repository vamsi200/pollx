module pollx;

import std::io;
import pollx::net;
import pollx::event;
import token;
import interest;

fn void main(String[] args) {
    LibcAllocator allocator;
    Poll poll = pollx::poll_init()!!;
    defer poll.close();

    Registry* registry   = poll.registry();
    event::Events events = event::init(&allocator, 128);
    defer events.free(&allocator);

    pollx::net::UnixAddress? unx_addr = net::unix_address("/tmp/pollx-testy.sock");
    if (catch unx_addr) return;

    UnixListener listener = net::unix_listen_at(unx_addr)!!;
    defer (void)listener.close();

    Token token = { .id = 1 };

    registry.register(&listener, token, interest::READABLE)!!;
    defer (void)registry.deregister(&listener);

    while (true) {
        poll.poll(&events, -1)!!;

        for (usz i = 0; i < events.len(); i++) {
            event::Event ev = events.get(i)!!;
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
