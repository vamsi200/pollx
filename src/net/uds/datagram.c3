module pollx::net;

import pollx;
import pollx::event;
import pollx::sys;
import std::net;
import std::net::os;
import token;
import interest;

struct UnixDatagram (Source) {
    SocketSource source;
}

fn UnixDatagram? unix_datagram_init() {
    NativeSocket sock = sys::unix_socket(os::SOCK_DGRAM)!;

    sys::RawSocket raw = { .sock = sock };

    return {
        .source = socket_source_init(raw),
    };
}

fn UnixDatagram? unix_datagram_bind(String path) {
    UnixAddress address = unix_address(path)!;
    return unix_datagram_bind_at(address);
}

fn UnixDatagram? unix_datagram_bind_at(UnixAddress address) {
    NativeSocket sock = sys::unix_socket(os::SOCK_DGRAM)!;

    defer catch (void)sock.close();

    sys::unix_bind(sock, &address.inner)!;

    sys::RawSocket raw = { .sock = sock };

    return {
        .source = socket_source_init(raw),
    };
}

fn UnixDatagram[2]? unix_datagram_pair() {
    NativeSocket[2] sockets = sys::unix_socket_pair(os::SOCK_DGRAM)!;

    UnixDatagram[2] datagrams;

    foreach (i, sock : sockets) {
        sys::RawSocket raw = { .sock = sock };
        datagrams[i].source = socket_source_init(raw);
    }

    return datagrams;
}

fn void? UnixDatagram.connect(&self, UnixAddress* address) {
    return sys::unix_connect(self.source.get().sock, &address.inner);
}

fn sz? UnixDatagram.send(&self, char[] buffer) {
    return self.source.@io(self.source.get().write(buffer));
}

fn sz? UnixDatagram.recv(&self, char[] buffer) {
    return self.source.@io(self.source.get().read(buffer));
}

fn sz? UnixDatagram.send_to(&self, char[] buffer, UnixAddress* address) {
    return self.source.@io(
        sys::udp_send_to(self.source.get().sock, buffer, address.inner.ptr(), address.inner.len)
    );
}

fn sz? UnixDatagram.recv_from(&self, char[] buffer, UnixAddress* address) {
    address.inner.len = (Socklen_t)sys::UnixSockAddr::size;

    return self.source.@io(
        sys::udp_recv_from(self.source.get().sock, buffer, address.inner.ptr(), &address.inner.len)
    );
}

fn sz? UnixDatagram.peek(&self, char[] buffer) {
    Socket socket = { .sock = self.source.get().sock };

    return self.source.@io(socket.peek(buffer));
}

fn sz? UnixDatagram.peek_from(&self, char[] buffer, UnixAddress* address) {
    address.inner.len = (Socklen_t)sys::UnixSockAddr::size;

    return self.source.@io(
        sys::udp_peek_from(self.source.get().sock, buffer, address.inner.ptr(), &address.inner.len)
    );
}

fn UnixAddress? UnixDatagram.local_address(&self) {
    return {
        .inner = sys::unix_local_address(self.source.get().sock)!,
    };
}

fn UnixAddress? UnixDatagram.peer_address(&self) {
    return {
        .inner = sys::unix_peer_address(self.source.get().sock)!,
    };
}

fn int UnixDatagram.fd(&self) => self.source.fd();

fn void? UnixDatagram.close(&self) {
    defer self.source.selector_id = 0;
    self.source.get().close()!;
}

fn void? UnixDatagram.register(
    &self,
    Registry* registry,
    Token token,
    Interest interests
) @dynamic => self.source.register(registry, token, interests);

fn void? UnixDatagram.reregister(
    &self,
    Registry* registry,
    Token token,
    Interest interests
) @dynamic => self.source.reregister(registry, token, interests);

fn void? UnixDatagram.deregister(
    &self,
    Registry* registry
) @dynamic => self.source.deregister(registry);
