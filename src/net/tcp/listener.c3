module pollx::net;

import pollx;
import pollx::event;
import pollx::sys;
import std::net;
import std::net::os;
import token;
import interest;

struct TcpListener (Source) {
    SocketSource source;
}

fn TcpListener? tcp_bind(
    String host,
    int port,
    int backlog = 128
) {
    AddrInfo* ai = net::addrinfo(
        host,
        port,
        os::AF_UNSPEC,
        os::SOCK_STREAM
    )!;

    defer os::freeaddrinfo(ai);

    return tcp_bind_to(ai, backlog);
}

fn TcpListener? tcp_bind_to(AddrInfo* ai, int backlog = 128) {
    fault last_error = net::GENERAL_ERROR;

    while (ai) {
        TcpListener? listener = tcp_bind_candidate(ai, backlog);

        if (catch err = listener) {
            last_error = err;
            ai = ai.ai_next;
            continue;
        }

        return listener;
    }

    return last_error~;
}
fn TcpListener? tcp_bind_candidate(
    AddrInfo* ai,
    int backlog
) @private {
    NativeSocket sock = sys::socket_init(
        ai.ai_family,
        ai.ai_socktype,
        ai.ai_protocol
    )!;

    defer catch (void)sock.close();

    Socket socket = { .sock = sock };
    socket.set_reuseaddr(true)!;

    sys::socket_bind(sock, ai.ai_addr, ai.ai_addrlen)!;
    sys::socket_listen(sock, backlog)!;

    sys::RawSocket raw = { .sock = sock };

    return {
        .source = socket_source_init(raw),
    };
}

fn TcpStream? TcpListener.accept(&self) {
    NativeSocket sock = sys::socket_accept(
        self.source.get().sock,
        (SockAddrPtr)null,
        null
    )!;

    sys::RawSocket raw = { .sock = sock };

    return {
        .source = socket_source_init(raw),
    };
}

fn int TcpListener.fd(&self) => self.source.fd();

fn InetAddress? TcpListener.local_address(&self) {
    Socket socket = { .sock = self.source.get().sock };
    return socket.local_address();
}

fn ushort? TcpListener.local_port(&self) {
    Socket socket = { .sock = self.source.get().sock };
    return socket.local_port();
}

fn void? TcpListener.close(&self) {
    defer self.source.selector_id = 0;
    self.source.get().close()!;
}

fn void? TcpListener.register(
    &self,
    Registry* registry,
    Token token,
    Interest interests
) @dynamic => self.source.register(registry, token, interests);

fn void? TcpListener.reregister(
    &self,
    Registry* registry,
    Token token,
    Interest interests
) @dynamic => self.source.reregister(registry, token, interests);

fn void? TcpListener.deregister(
    &self,
    Registry* registry
) @dynamic => self.source.deregister(registry);
