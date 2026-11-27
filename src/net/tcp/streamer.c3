module pollx::net;

import pollx;
import pollx::event;
import pollx::sys;
import std::net;
import std::net::os;
import token;
import interest;
import libc;

struct TcpStream (Source) {
    SocketSource source;
}

fn TcpStream? tcp_connect(String host, int port) {
    AddrInfo* ai = net::addrinfo(
        host,
        port,
        os::AF_UNSPEC,
        os::SOCK_STREAM
    )!;

    defer os::freeaddrinfo(ai);

    return tcp_connect_to(ai);
}

fn TcpStream? tcp_connect_to(AddrInfo* ai) {
    fault last_error = net::GENERAL_ERROR;

    while (ai) {
        TcpStream? stream = tcp_connect_candidate(ai);

        if (catch err = stream) {
            last_error = err;
            ai = ai.ai_next;
            continue;
        }

        return stream;
    }

    return last_error~;
}

fn TcpStream? tcp_connect_candidate(AddrInfo* ai) @private {
    NativeSocket sock = sys::socket_init(
        ai.ai_family,
        ai.ai_socktype,
        ai.ai_protocol
    )!;

    defer catch (void)sock.close();

    sys::socket_connect(
        sock,
        ai.ai_addr,
        ai.ai_addrlen
    )!;

    sys::RawSocket raw = { .sock = sock };

    return {
        .source = socket_source_init(raw),
    };
}

fn sz? TcpStream.read(&self, char[] buffer) {
    return self.source.@io(
        self.source.get().read(buffer)
    );
}

fn sz? TcpStream.write(&self, char[] buffer) {
    return self.source.@io(
        self.source.get().write(buffer)
    );
}

fn sz? TcpStream.peek(&self, char[] buffer) {
    Socket socket = { .sock = self.source.get().sock };

    return self.source.@io(socket.peek(buffer));
}

fn void? TcpStream.shutdown(
    &self,
    SocketShutdownHow how
) {
    Socket socket = { .sock = self.source.get().sock };
    return socket.shutdown(how);
}

fn void? TcpStream.check_connection(&self) {
    return sys::socket_check_connection(
        self.source.get().sock
    );
}

fn InetAddress? TcpStream.local_address(&self) {
    Socket socket = { .sock = self.source.get().sock };
    return socket.local_address();
}

fn ushort? TcpStream.local_port(&self) {
    Socket socket = { .sock = self.source.get().sock };
    return socket.local_port();
}

fn InetAddress? TcpStream.peer_address(&self) {
    Socket socket = { .sock = self.source.get().sock };
    return socket.peer_address();
}

fn ushort? TcpStream.peer_port(&self) {
    Socket socket = { .sock = self.source.get().sock };
    return socket.peer_port();
}

fn void? TcpStream.set_keepalive(&self, bool enabled) {
    Socket socket = { .sock = self.source.get().sock };
    return socket.set_keepalive(enabled);
}

fn bool? TcpStream.get_keepalive(&self) {
    Socket socket = { .sock = self.source.get().sock };
    return socket.get_keepalive();
}

fn int TcpStream.fd(&self) => self.source.fd();

fn void? TcpStream.close(&self) {
    defer self.source.selector_id = 0;
    self.source.get().close()!;
}

fn void? TcpStream.register(
    &self,
    Registry* registry,
    Token token,
    Interest interests
) @dynamic => self.source.register(registry, token, interests);

fn void? TcpStream.reregister(
    &self,
    Registry* registry,
    Token token,
    Interest interests
) @dynamic => self.source.reregister(registry, token, interests);

fn void? TcpStream.deregister(
    &self,
    Registry* registry
) @dynamic => self.source.deregister(registry);
