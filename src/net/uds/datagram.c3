module pollx::net::unix_datagram;

import pollx::poll;
import pollx::source;
import pollx::net::socket_source @public;
import pollx::io_source @public;
import pollx::sys::socket @public;
import std::net;
import std::net::os;
import pollx::token;
import pollx::interest;
import pollx::net::unix_address;
import pollx::sys::unix_socket @public;
import pollx::sys::datagram @public;

struct UnixDatagram (Source) {
    SocketSource source;
}

<*
 Create an unbound nonblocking Unix datagram socket. The caller owns its descriptor.
 @return `Owning nonblocking Unix datagram socket or a fault.`
*>
fn UnixDatagram? init() {
    NativeSocket sock = unix_socket::init(os::SOCK_DGRAM)!;

    sys::socket::RawSocket raw = { .sock = sock };

    return {
        .source = socket_source::init(raw),
    };
}

<*
 Bind a nonblocking Unix datagram socket to a filesystem path. Unlinking the path is the
 application responsibility.
 @param path : `Filesystem socket path.`
 @return `Owning nonblocking Unix datagram socket or a fault.`
*>
fn UnixDatagram? bind(String path) {
    UnixAddress address = unix_address::from_path(path)!;
    return bind_at(address);
}

<*
 Bind a nonblocking Unix datagram socket to the supplied filesystem or abstract address.
 Release the descriptor if binding fails.
 @param address : `Address value or native address buffer used by the operation.`
 @return `Owning nonblocking Unix datagram socket or a fault.`
*>
fn UnixDatagram? bind_at(UnixAddress address) {
    NativeSocket sock = unix_socket::init(os::SOCK_DGRAM)!;

    defer catch (void)sock.close();

    unix_socket::bind(sock, &address.inner)!;

    sys::socket::RawSocket raw = { .sock = sock };

    return {
        .source = socket_source::init(raw),
    };
}

<*
 Create two connected nonblocking Unix datagram endpoints. Each endpoint owns its descriptor
 and preserves message boundaries.
 @return `Two connected owning socket endpoints.`
*>
fn UnixDatagram[2]? pair() {
    NativeSocket[2] sockets = unix_socket::pair(os::SOCK_DGRAM)!;

    UnixDatagram[2] datagrams;

    foreach (i, sock : sockets) {
        sys::socket::RawSocket raw = { .sock = sock };
        datagrams[i].source = socket_source::init(raw);
    }

    return datagrams;
}

<*
 Associate this datagram socket with a supplied filesystem or abstract Unix peer address.
 @param address : `Address value or native address buffer used by the operation.`
*>
fn void? UnixDatagram.connect(&self, UnixAddress* address) {
    return unix_socket::connect(self.source.get().sock, &address.inner);
}

<*
 Send one datagram to the connected peer without blocking. The returned count is the number of
 bytes sent.
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @return `Number of bytes sent.`
*>
fn sz? UnixDatagram.send(&self, char[] buffer) {
    return self.source.@io(self.source.get().write(buffer));
}

<*
 Receive one datagram without blocking. A zero-byte datagram is valid; an empty queue returns
 WOULD_BLOCK. Excess bytes may be truncated if the buffer is too small.
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @return `Number of bytes received.`
*>
fn sz? UnixDatagram.recv(&self, char[] buffer) {
    return self.source.@io(self.source.get().read(buffer));
}

<*
 Send one datagram to the supplied destination address without connecting the socket.
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @param address : `Address value or native address buffer used by the operation.`
 @return `Number of bytes sent.`
*>
fn sz? UnixDatagram.send_to(&self, char[] buffer, UnixAddress* address) {
    if (address.inner.len > (Socklen_t)unix_socket::UnixSockAddr::size) {
        return unix_address::INVALID_UNIX_ADDRESS_LENGTH~;
    }

    return self.source.@io(
        datagram::send_to(self.source.get().sock, buffer, address.inner.ptr(), address.inner.len)
    );
}

<*
 Receive one datagram and populate the supplied sender address. A zero-length datagram is
 valid; an empty queue returns WOULD_BLOCK.
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @param address : `Address value or native address buffer used by the operation.`
 @return `Number of bytes received.`
*>
fn sz? UnixDatagram.recv_from(&self, char[] buffer, UnixAddress* address) {
    *address = { };
    address.inner.len = (Socklen_t)unix_socket::UnixSockAddr::size;

    return self.source.@io(
        datagram::recv_from(self.source.get().sock, buffer, address.inner.ptr(), &address.inner.len)
    );
}

<*
 Inspect the next datagram without consuming the data. Return a byte count or a socket fault.
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @return `Number of bytes inspected.`
*>
fn sz? UnixDatagram.peek(&self, char[] buffer) {
    Socket socket = { .sock = self.source.get().sock };

    return self.source.@io(socket.peek(buffer));
}

<*
 Inspect the next datagram and its sender address without consuming the datagram.
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @param address : `Address value or native address buffer used by the operation.`
 @return `Number of bytes inspected.`
*>
fn sz? UnixDatagram.peek_from(&self, char[] buffer, UnixAddress* address) {
    *address = { };
    address.inner.len = (Socklen_t)unix_socket::UnixSockAddr::size;

    return self.source.@io(
        datagram::peek_from(self.source.get().sock, buffer, address.inner.ptr(), &address.inner.len)
    );
}

<*
 Return the local Unix address and its native length.
 @return `Local socket address.`
*>
fn UnixAddress? UnixDatagram.local_address(&self) {
    return {
        .inner = unix_socket::local_address(self.source.get().sock)!,
    };
}

<*
 Return the connected peer's Unix address and its native length.
 @return `Peer socket address.`
*>
fn UnixAddress? UnixDatagram.peer_address(&self) {
    return {
        .inner = unix_socket::peer_address(self.source.get().sock)!,
    };
}

<*
 Return the underlying native descriptor as a borrowed integer.
 @return `Borrowed native descriptor.`
*>
fn int UnixDatagram.fd(&self) => self.source.fd();

<*
 Close and invalidate the owned socket descriptor and clear its selector association.
 Closing does not unlink a filesystem socket path.
*>
fn void? UnixDatagram.close(&self) {
    defer self.source.selector_id = 0;
    self.source.get().close()!;
}

<*
 Register this socket with the registry using token and the requested readiness interests. The
 socket retains ownership of its descriptor.
 @param registry : `Registry associated with the target poller.`
 @param token : `Caller-defined token returned with readiness events.`
 @param interests : `Readiness interests to register.`
*>
fn void? UnixDatagram.register(
    &self,
    Registry* registry,
    Token token,
    Interest interests
) @dynamic => self.source.register(registry, token, interests);

<*
 Replace this socket's existing registration token or interests in its associated registry.
 @param registry : `Registry associated with the target poller.`
 @param token : `Caller-defined token returned with readiness events.`
 @param interests : `Readiness interests to register.`
*>
fn void? UnixDatagram.reregister(
    &self,
    Registry* registry,
    Token token,
    Interest interests
) @dynamic => self.source.reregister(registry, token, interests);

<*
 Remove this socket from its associated registry without closing the socket.
 @param registry : `Registry associated with the target poller.`
*>
fn void? UnixDatagram.deregister(
    &self,
    Registry* registry
) @dynamic => self.source.deregister(registry);
