module pollx::net::unix_listener;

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
import pollx::net::unix_stream;
import pollx::sys::unix_socket @public;

struct UnixListener (Source) {
    SocketSource source;
}

<*
 Bind a nonblocking Unix stream listener to a filesystem path. The application must unlink the
 socket path when appropriate.
 @param path : `Filesystem socket path.`
 @param backlog : `Requested maximum pending connection backlog.`
 @return `Owning nonblocking Unix listener or a fault.`
*>
fn UnixListener? bind(String path, int backlog = 128) {
    UnixAddress address = unix_address::from_path(path)!;
    return bind_at(address, backlog);
}

<*
 Bind and listen on the supplied filesystem or abstract Unix address. Close the descriptor on
 initialization failure; filesystem path cleanup belongs to the application.
 @param address : `Address value or native address buffer used by the operation.`
 @param backlog : `Requested maximum pending connection backlog.`
 @return `Owning nonblocking Unix listener or a fault.`
*>
fn UnixListener? bind_at(UnixAddress address, int backlog = 128) {
    NativeSocket sock = unix_socket::init(os::SOCK_STREAM)!;

    defer catch (void)sock.close();

    unix_socket::bind(sock, &address.inner)!;
    sys::socket::listen(sock, backlog)!;

    sys::socket::RawSocket raw = { .sock = sock };

    return {
        .source = socket_source::init(raw),
    };
}

<*
 Accept one pending nonblocking stream connection and return a newly owned stream. An empty
 accept queue returns WOULD_BLOCK.
 @return `Newly accepted socket or a fault.`
*>
fn UnixStream? UnixListener.accept(&self) {
    NativeSocket sock = sys::socket::accept(self.source.get().sock, (SockAddrPtr)null, null)!;

    sys::socket::RawSocket raw = { .sock = sock };

    return {
        .source = socket_source::init(raw),
    };
}

<*
 Return the local Unix address and its native length.
 @return `Local socket address.`
*>
fn UnixAddress? UnixListener.local_address(&self) {
    return {
        .inner = unix_socket::local_address(self.source.get().sock)!,
    };
}

<*
 Return the underlying native descriptor as a borrowed integer.
 @return `Borrowed native descriptor.`
*>
fn int UnixListener.fd(&self) => self.source.fd();

<*
 Close and invalidate the owned socket descriptor and clear its selector association.
 Closing does not unlink a filesystem socket path.
*>
fn void? UnixListener.close(&self) {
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
fn void? UnixListener.register(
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
fn void? UnixListener.reregister(
    &self,
    Registry* registry,
    Token token,
    Interest interests
) @dynamic => self.source.reregister(registry, token, interests);

<*
 Remove this socket from its associated registry without closing the socket.
 @param registry : `Registry associated with the target poller.`
*>
fn void? UnixListener.deregister(
    &self,
    Registry* registry
) @dynamic => self.source.deregister(registry);