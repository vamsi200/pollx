module echo;

import std::io;
import pollx::net;
import pollx::event;
import pollx::token;
import pollx::interest;
import pollx::poll;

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

        sz? res = self.stream.write("RECEIVED: ");
        sz? n = self.stream.write(data);

        if (catch err = n) {
            if (err == io::INTERRUPTED) continue;
            if (err == io::WOULD_BLOCK) return false;

            return err~;
        }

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
        TcpStream? stream = listener.accept();

        if (catch err = stream) {
            if (err == io::WOULD_BLOCK) return;
            if (err == io::INTERRUPTED) continue;

            return err~;
        }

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

