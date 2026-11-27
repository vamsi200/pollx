module pollx::net;

import pollx;
import pollx::event;
import pollx::sys;
import std::net;
import std::net::os;
import token;
import interest;

struct UdpSocket (Source) {
    SocketSource source;
}

struct DatagramAddress {
    ulong[16] storage;
    Socklen_t len;
}

fn SockAddrPtr DatagramAddress.ptr(&self) => (SockAddrPtr)&self.storage;

fn UdpSocket? udp_bind(String host, int port) {
    AddrInfo* ai = net::addrinfo(host, port, os::AF_UNSPEC, os::SOCK_DGRAM)!;

    defer os::freeaddrinfo(ai);

    return udp_bind_to(ai);
}

fn UdpSocket? udp_bind_to(AddrInfo* ai) {
    fault last_error = net::GENERAL_ERROR;

    while (ai) {
        UdpSocket? socket = udp_bind_candidate(ai);

        if (catch err = socket) {
            last_error = err;
            ai = ai.ai_next;
            continue;
        }

        return socket;
    }

    return last_error~;
}

fn UdpSocket? udp_bind_candidate(AddrInfo* ai) @private {
    NativeSocket sock = sys::socket_init(ai.ai_family, ai.ai_socktype, ai.ai_protocol)!;

    defer catch (void)sock.close();

    sys::socket_bind(sock, ai.ai_addr, ai.ai_addrlen)!;

    sys::RawSocket raw = { .sock = sock };

    return {
        .source = socket_source_init(raw),
    };
}

fn void? UdpSocket.connect(&self, AddrInfo* ai) {
    return sys::socket_connect(self.source.get().sock, ai.ai_addr, ai.ai_addrlen);
}

fn sz? UdpSocket.send(&self, char[] buffer) {
    return self.source.@io(self.source.get().write(buffer));
}

fn sz? UdpSocket.recv(&self, char[] buffer) {
    return self.source.@io(self.source.get().read(buffer));
}

fn sz? UdpSocket.send_to(&self, char[] buffer, DatagramAddress* address) {
    return self.source.@io(
        sys::udp_send_to(self.source.get().sock, buffer, address.ptr(), address.len)
    );
}

fn sz? UdpSocket.send_to_addrinfo(&self, char[] buffer, AddrInfo* ai) {
    return self.source.@io(
        sys::udp_send_to(self.source.get().sock, buffer, ai.ai_addr, ai.ai_addrlen)
    );
}

fn sz? UdpSocket.recv_from(&self, char[] buffer, DatagramAddress* address) {
    address.len = (Socklen_t)address.storage.len;

    return self.source.@io(
        sys::udp_recv_from(self.source.get().sock, buffer, address.ptr(), &address.len)
    );
}

fn sz? UdpSocket.peek(&self, char[] buffer) {
    Socket socket = {
        .sock = self.source.get().sock,
    };

    return self.source.@io(socket.peek(buffer));
}

fn sz? UdpSocket.peek_from(&self, char[] buffer, DatagramAddress* address) {
    address.len = (Socklen_t)address.storage.len;

    return self.source.@io(
        sys::udp_peek_from(self.source.get().sock, buffer, address.ptr(), &address.len)
    );
}

fn InetAddress? UdpSocket.local_address(&self) {
    Socket socket = {
        .sock = self.source.get().sock,
    };

    return socket.local_address();
}

fn ushort? UdpSocket.local_port(&self) {
    Socket socket = {
        .sock = self.source.get().sock,
    };

    return socket.local_port();
}

fn InetAddress? UdpSocket.peer_address(&self) {
    Socket socket = {
        .sock = self.source.get().sock,
    };

    return socket.peer_address();
}

fn ushort? UdpSocket.peer_port(&self) {
    Socket socket = {
        .sock = self.source.get().sock,
    };

    return socket.peer_port();
}

fn void? UdpSocket.set_broadcast(&self, bool enabled) {
    Socket socket = {
        .sock = self.source.get().sock,
    };

    return socket.set_broadcast(enabled);
}

fn bool? UdpSocket.get_broadcast(&self) {
    Socket socket = {
        .sock = self.source.get().sock,
    };

    return socket.get_broadcast();
}

fn void? UdpSocket.set_reuseaddr(&self, bool enabled) {
    Socket socket = {
        .sock = self.source.get().sock,
    };

    return socket.set_reuseaddr(enabled);
}

fn bool? UdpSocket.get_reuseaddr(&self) {
    Socket socket = {
        .sock = self.source.get().sock,
    };

    return socket.get_reuseaddr();
}

fn int UdpSocket.fd(&self) => self.source.fd();

fn void? UdpSocket.close(&self) {
    defer self.source.selector_id = 0;
    self.source.get().close()!;
}

fn void? UdpSocket.register(
    &self,
    Registry* registry,
    Token token,
    Interest interests
) @dynamic => self.source.register(registry, token, interests);

fn void? UdpSocket.reregister(
    &self,
    Registry* registry,
    Token token,
    Interest interests
) @dynamic => self.source.reregister(registry, token, interests);

fn void? UdpSocket.deregister(
    &self,
    Registry* registry
) @dynamic => self.source.deregister(registry);
