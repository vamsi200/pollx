module pollx;

import std::io;
import pollx::net;
import pollx::event;
import token;
import interest;

const usz MAX_CLIENTS    = 1024;
const usz BUFFER_SIZE    = 8192;
const usz LISTENER_TOKEN = 0;

struct Client {
    TcpStream stream;

    bool active;
    bool writable;
    bool eof;

    char[BUFFER_SIZE] buffer;
    usz offset;
    usz pending;
}

fn void? Client.update_interest(&self, Registry* registry, Token token) {
    bool needs_write = self.pending > 0;

    if (self.writable == needs_write) return;

    Interest interests = interest::READABLE;

    if (needs_write) {
        interests = interests | interest::WRITABLE;
    }

    registry.reregister(&self.stream, token, interests)!;
    self.writable = needs_write;
}

fn void Client.close(&self, Registry* registry) {
    if (!self.active) return;

    (void)registry.deregister(&self.stream);
    (void)self.stream.close();

    *self = { };
}

fn bool? Client.flush(&self) {
    while (self.pending > 0) {
        char[] data = self.buffer[self.offset:self.pending];

        sz? result = self.stream.write(data);

        if (catch err = result) {
            if (err == io::INTERRUPTED) continue;
            if (err == io::WOULD_BLOCK) return false;

            return err~;
        }

        sz n = result;

        if (n == 0) return false;

        self.offset += (usz)n;
        self.pending -= (usz)n;
    }

    self.offset = 0;

    return true;
}

fn bool? Client.process(&self, Registry* registry, Token token) {
    if (self.pending > 0) {
        if (!self.flush()!) {
            self.update_interest(registry, token)!;
            return true;
        }
    }

    if (self.eof) return false;

    // Drain the socket until WOULD_BLOCK.
    while (true) {
        sz? result = self.stream.read(self.buffer[..]);

        if (catch err = result) {
            if (err == io::INTERRUPTED) continue;
            if (err == io::WOULD_BLOCK) break;

            return err~;
        }

        sz n = result;

        if (n == 0) {
            self.eof = true;
            return false;
        }

        self.offset = 0;
        self.pending = (usz)n;

        // Echo the received data.
        if (!self.flush()!) {
            self.update_interest(registry, token)!;
            return true;
        }
    }

    self.update_interest(registry, token)!;

    return true;
}

fn void? accept_clients(TcpListener* listener, Registry* registry, Client[] clients) {
    while (true) {
        TcpStream? result = listener.accept();

        if (catch err = result) {
            if (err == io::WOULD_BLOCK) return;
            if (err == io::INTERRUPTED) continue;

            return err~;
        }

        TcpStream stream = result;

        usz index = MAX_CLIENTS;

        for (usz i = 0; i < clients.len; i++) {
            if (!clients[i].active) {
                index = i;
                break;
            }
        }

        if (index == MAX_CLIENTS) {
            io::printn("Connection rejected: server full");
            (void)stream.close();
            continue;
        }

        Client* client = &clients[index];

        *client = {
            .stream = stream,
            .active = true,
        };

        Token token = {
            .id = index + 1,
        };

        if (catch err = registry.register(&client.stream, token, interest::READABLE)) {
            io::printfn("Registration failed: %s", err);

            (void)client.stream.close();
            *client = { };

            continue;
        }

        io::printfn("Connected: token=%d fd=%d", token.id, client.stream.fd());
    }
}

fn int main(String[] args) {
    LibcAllocator allocator;

    Poll poll = poll_init()!!;
    defer poll.close();

    Registry* registry = poll.registry();

    event::Events events = event::events_init(&allocator, 256);
    defer events.free(&allocator);

    TcpListener listener = net::tcp_bind("127.0.0.1", 8080)!!;

    defer (void)listener.close();

    Token listener_token = {
        .id = LISTENER_TOKEN,
    };

    registry.register(&listener, listener_token, interest::READABLE)!!;

    defer (void)registry.deregister(&listener);

    Client[] clients = alloc::alloc_array(&allocator, Client, (sz)MAX_CLIENTS);

    defer mem::alloc::free(&allocator, clients);

    foreach (&client : clients) {
        *client = { };
    }

    defer {
        foreach (&client : clients) {
            client.close(registry);
        }
    }

    io::printn("TCP Echo Server");
    io::printn("Listening on 127.0.0.1:8080");
    io::printfn("Maximum connections: %d", MAX_CLIENTS);

    while (true) {
        poll.poll(&events, -1)!!;

        for (usz i = 0; i < events.len(); i++) {
            event::Event ev    = events.get(i)!!;
            Token token = ev.token();

            if (token.id == LISTENER_TOKEN) {
                accept_clients(&listener, registry, clients)!!;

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
