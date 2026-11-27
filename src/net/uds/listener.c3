module pollx::net;

import pollx;
import pollx::event;
import pollx::sys;
import std::net;
import std::net::os;
import token;
import interest;

struct UnixListener (Source) {
    SocketSource source;
}

fn UnixListener? unix_listen(String path, int backlog = 128) {
    UnixAddress address = unix_address(path)!;
    return unix_listen_at(address, backlog);
}

fn UnixListener? unix_listen_at(UnixAddress address, int backlog = 128) {
    NativeSocket sock = sys::unix_socket(os::SOCK_STREAM)!;

    defer catch (void)sock.close();

    sys::unix_bind(sock, &address.inner)!;
    sys::socket_listen(sock, backlog)!;

    sys::RawSocket raw = { .sock = sock };

    return {
        .source = socket_source_init(raw),
    };
}

fn UnixStream? UnixListener.accept(&self) {
    NativeSocket sock = sys::socket_accept(self.source.get().sock, (SockAddrPtr)null, null)!;

    sys::RawSocket raw = { .sock = sock };

    return {
        .source = socket_source_init(raw),
    };
}

fn UnixAddress? UnixListener.local_address(&self) {
    return {
        .inner = sys::unix_local_address(self.source.get().sock)!,
    };
}

fn int UnixListener.fd(&self) => self.source.fd();

fn void? UnixListener.close(&self) {
    defer self.source.selector_id = 0;
    self.source.get().close()!;
}

fn void? UnixListener.register(
    &self,
    Registry* registry,
    Token token,
    Interest interests
) @dynamic => self.source.register(registry, token, interests);

fn void? UnixListener.reregister(
    &self,
    Registry* registry,
    Token token,
    Interest interests
) @dynamic => self.source.reregister(registry, token, interests);

fn void? UnixListener.deregister(
    &self,
    Registry* registry
) @dynamic => self.source.deregister(registry);
