import std::io;
import pollx::net;
import pollx::event;
import token;
import interest;

fn void main(String[] args) {
    LibcAllocator allocator;

    Poll poll = pollx::poll_init()!!;
    defer poll.close();

    Registry* registry = poll.registry();

    event::Events events = event::init(&allocator, 128);
    defer events.free(&allocator);

    UdpSocket socket = net::udp_bind("127.0.0.1", 8080)!!;
    defer (void)socket.close();

    Token token = { .id = 1 };

    registry.register(&socket, token, interest::READABLE)!!;

    defer (void)registry.deregister(&socket);

    char[65536] buffer;

    io::printn("UDP Echo Server");
    io::printn("Listening on 127.0.0.1:8080");

    while (true) {
        poll.poll(&events, -1)!!;

        for (usz i = 0; i < events.len(); i++) {
            event::Event ev = events.get(i)!!;

            if (ev.token().id != 1) continue;
            if (!ev.is_readable()) continue;

            while (true) {
                DatagramAddress sender;

                sz? result = socket.recv_from(buffer[..], &sender);

                if (catch err = result) {
                    if (err == io::WOULD_BLOCK) break;
                    if (err == io::INTERRUPTED) continue;

                    io::printfn("Receive failed: %s", err);
                    break;
                }

                sz n = result;

                io::printfn("Received datagram: %d bytes", n);

                sz? sent = socket.send_to(buffer[0:(usz)n], &sender);

                if (catch err = sent) {
                    io::printfn("Send failed: %s", err);
                    continue;
                }

                io::printfn("Echoed datagram: %d bytes", sent);
            }
        }
    }
}
