import echo;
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

    event::Events events = event::init(&allocator, 256);
    defer events.free(&allocator);

    TcpListener listener = net::tcp_bind("127.0.0.1", 8080)!!;

    defer (void)listener.close();

    Token listener_token = {
        .id = echo::LISTENER_TOKEN,
    };

    registry.register(&listener, listener_token, interest::READABLE)!!;

    defer (void)registry.deregister(&listener);

    Client[] clients = alloc::alloc_array(&allocator, Client, (sz)echo::MAX_CLIENTS);

    defer mem::alloc::free(&allocator, clients);

    defer {
        foreach (&client : clients) {
            client.close(registry);
        }
    }

    io::printn("TCP Echo Server");
    io::printn("Listening on 127.0.0.1:8080");
    io::printfn("Maximum connections: %d", echo::MAX_CLIENTS);

    while (true) {
        poll.poll(&events, -1)!!;

        for (usz i = 0; i < events.len(); i++) {
            event::Event ev = events.get(i)!!;
            Token token     = ev.token();

            if (token.id == echo::LISTENER_TOKEN) {
                echo::accept_clients(&listener, registry, clients)!!;

                continue;
            }

            usz index = token.id - 1;

            if (index >= clients.len) continue;

            Client* client = &clients[index];

            if (!client.active) continue;

            if (ev.is_error()) {
                io::printfn("Socket error: token=%d", token.id);
                client.close(registry);
                continue;
            }

            bool? alive = client.process(registry, token);

            if (catch err = alive) {
                io::printfn("Connection error: token=%d error=%s", token.id, err);
                client.close(registry);
                continue;
            }

            if (!alive) {
                io::printfn("Disconnected: token=%d", token.id);
                client.close(registry);
            }
        }
    }
}
