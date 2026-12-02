module pollx::net::unix_stream;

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

struct UnixStream (Source) {
    SocketSource source;
}

<*
 Attempt a nonblocking Unix stream connection to the supplied filesystem path.
 @param path : `Filesystem socket path.`
 @return `Owning nonblocking Unix stream or a fault.`
*>
fn UnixStream? connect(String path) {
    UnixAddress address = unix_address::from_path(path)!;
    return connect_at(address);
}

<*
 Attempt a nonblocking Unix stream connection to the supplied filesystem or abstract address.
 Release the descriptor on failure.
 @param address : `Address value or native address buffer used by the operation.`
 @return `Owning nonblocking Unix stream or a fault.`
*>
fn UnixStream? connect_at(UnixAddress address) {
    NativeSocket sock = unix_socket::init(os::SOCK_STREAM)!;

    defer catch (void)sock.close();

    unix_socket::connect(sock, &address.inner)!;

    sys::socket::RawSocket raw = { .sock = sock };

    return {
        .source = socket_source::init(raw),
    };
}

<*
 Create two connected nonblocking Unix stream endpoints. Each endpoint owns its own descriptor
 and must be closed independently.
 @return `Two connected owning socket endpoints.`
*>
fn UnixStream[2]? pair() {
    NativeSocket[2] sockets = unix_socket::pair(os::SOCK_STREAM)!;

    UnixStream[2] streams;

    foreach (i, sock : sockets) {
        sys::socket::RawSocket raw = { .sock = sock };
        streams[i].source = socket_source::init(raw);
    }

    return streams;
}

<*
 Read available bytes into buffer without blocking. A return of zero means stream EOF for a
 nonempty buffer; WOULD_BLOCK means no bytes are currently available.
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @return `Number of bytes read.`
*>
fn sz? UnixStream.read(&self, char[] buffer) {
    return self.source.@io(self.source.get().read(buffer));
}

<*
 Write bytes without blocking. A successful write may consume only part of the buffer; the
 caller must handle the remaining bytes.
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @return `Number of bytes written.`
*>
fn sz? UnixStream.write(&self, char[] buffer) {
    return self.source.@io(self.source.get().write(buffer));
}

<*
 Inspect available stream bytes without consuming the data. Return a byte count or a socket
 fault.
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @return `Number of bytes inspected.`
*>
fn sz? UnixStream.peek(&self, char[] buffer) {
    Socket socket = { .sock = self.source.get().sock };

    return self.source.@io(socket.peek(buffer));
}

<*
 Shut down the selected direction of the connected stream without closing the descriptor.
 @param how : `Stream direction to shut down.`
*>
fn void? UnixStream.shutdown(&self, SocketShutdownHow how) {
    Socket socket = { .sock = self.source.get().sock };
    return socket.shutdown(how);
}

<*
 Return the local Unix address and its native length.
 @return `Local socket address.`
*>
fn UnixAddress? UnixStream.local_address(&self) {
    return {
        .inner = unix_socket::local_address(self.source.get().sock)!,
    };
}

<*
 Return the connected peer's Unix address and its native length.
 @return `Peer socket address.`
*>
fn UnixAddress? UnixStream.peer_address(&self) {
    return {
        .inner = unix_socket::peer_address(self.source.get().sock)!,
    };
}

<*
 Return the underlying native descriptor as a borrowed integer.
 @return `Borrowed native descriptor.`
*>
fn int UnixStream.fd(&self) => self.source.fd();

<*
 Close and invalidate the owned socket descriptor and clear its selector association.
 Closing does not unlink a filesystem socket path.
*>
fn void? UnixStream.close(&self) {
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
fn void? UnixStream.register(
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
fn void? UnixStream.reregister(
    &self,
    Registry* registry,
    Token token,
    Interest interests
) @dynamic => self.source.reregister(registry, token, interests);

<*
 Remove this socket from its associated registry without closing the socket.
 @param registry : `Registry associated with the target poller.`
*>
fn void? UnixStream.deregister(
    &self,
    Registry* registry
) @dynamic => self.source.deregister(registry);
