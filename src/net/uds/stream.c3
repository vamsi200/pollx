module pollx::net;

import pollx;
import pollx::event;
import pollx::sys;
import std::net;
import std::net::os;
import token;
import interest;

struct UnixStream (Source) {
    SocketSource source;
}

fn UnixStream? unix_stream_connect(String path) {
    UnixAddress address = unix_address(path)!;
    return unix_stream_connect_at(address);
}

fn UnixStream? unix_stream_connect_at(UnixAddress address) {
    NativeSocket sock = sys::unix_socket(os::SOCK_STREAM)!;

    defer catch (void)sock.close();

    sys::unix_connect(sock, &address.inner)!;

    sys::RawSocket raw = { .sock = sock };

    return {
        .source = socket_source_init(raw),
    };
}

fn UnixStream[2]? unix_stream_pair() {
    NativeSocket[2] sockets = sys::unix_socket_pair(os::SOCK_STREAM)!;

    UnixStream[2] streams;

    foreach (i, sock : sockets) {
        sys::RawSocket raw = { .sock = sock };
        streams[i].source = socket_source_init(raw);
    }

    return streams;
}

fn sz? UnixStream.read(&self, char[] buffer) {
    return self.source.@io(self.source.get().read(buffer));
}

fn sz? UnixStream.write(&self, char[] buffer) {
    return self.source.@io(self.source.get().write(buffer));
}

fn sz? UnixStream.peek(&self, char[] buffer) {
    Socket socket = { .sock = self.source.get().sock };

    return self.source.@io(socket.peek(buffer));
}

fn void? UnixStream.shutdown(&self, SocketShutdownHow how) {
    Socket socket = { .sock = self.source.get().sock };
    return socket.shutdown(how);
}

fn UnixAddress? UnixStream.local_address(&self) {
    return {
        .inner = sys::unix_local_address(self.source.get().sock)!,
    };
}

fn UnixAddress? UnixStream.peer_address(&self) {
    return {
        .inner = sys::unix_peer_address(self.source.get().sock)!,
    };
}

fn int UnixStream.fd(&self) => self.source.fd();

fn void? UnixStream.close(&self) {
    defer self.source.selector_id = 0;
    self.source.get().close()!;
}

fn void? UnixStream.register(
    &self,
    Registry* registry,
    Token token,
    Interest interests
) @dynamic => self.source.register(registry, token, interests);

fn void? UnixStream.reregister(
    &self,
    Registry* registry,
    Token token,
    Interest interests
) @dynamic => self.source.reregister(registry, token, interests);

fn void? UnixStream.deregister(
    &self,
    Registry* registry
) @dynamic => self.source.deregister(registry);
