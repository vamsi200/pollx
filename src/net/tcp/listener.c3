module pollx::net::tcp;

import pollx::poll;
import pollx::source;
import pollx::net::socket_source;
import pollx::sys::socket;
import std::net;
import std::net::os;
import pollx::token;
import pollx::interest;

struct TcpListener (Source) {
    SocketSource source;
}

<*
 Resolve host and port, then bind and listen on the first usable address candidate. The
 returned listener is nonblocking and owns its descriptor.
 @param host : `Host name or numeric IP address to resolve.`
 @param port : `Local or peer port in host byte order; zero may request an ephemeral local port when binding.`
 @param backlog : `Requested maximum pending connection backlog.`
 @return `Owning nonblocking TCP socket or a fault.`
*>
fn TcpListener? bind(
    String host,
    int port,
    int backlog = 128
) {
    AddrInfo* ai = std::net::addrinfo(
        host,
        port,
        os::AF_UNSPEC,
        os::SOCK_STREAM
    )!;

    defer os::freeaddrinfo(ai);

    return bind_to(ai, backlog);
}

<*
 Try the supplied address-info chain until a TCP listener can be bound and placed in listening
 mode. The address-info chain remains owned by the caller.
 @param ai : `Address-info entry or chain supplied by the caller.`
 @param backlog : `Requested maximum pending connection backlog.`
 @return `Owning nonblocking TCP socket or a fault.`
*>
fn TcpListener? bind_to(AddrInfo* ai, int backlog = 128) {
    fault last_error = std::net::GENERAL_ERROR;

    while (ai) {
        TcpListener? listener = bind_candidate(ai, backlog);

        if (catch err = listener) {
            last_error = err;
            ai = ai.ai_next;
            continue;
        }

        return listener;
    }

    return last_error~;
}

<*
 Create one nonblocking TCP listener, enable address reuse, bind and listen.
 @param ai : `Address-info entry or chain supplied by the caller.`
 @param backlog : `Requested maximum pending connection backlog.`
 @return `Owning nonblocking TCP socket or a fault.`
*>
fn TcpListener? bind_candidate(
    AddrInfo* ai,
    int backlog
) @private {
    NativeSocket sock = sys::socket::init(
        ai.ai_family,
        ai.ai_socktype,
        ai.ai_protocol
    )!;

    defer catch (void)sock.close();

    Socket socket = { .sock = sock };
    socket.set_reuseaddr(true)!;

    sys::socket::bind(sock, ai.ai_addr, ai.ai_addrlen)!;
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
fn TcpStream? TcpListener.accept(&self) {
    NativeSocket sock = sys::socket::accept(
        self.source.get().sock,
        (SockAddrPtr)null,
        null
    )!;

    sys::socket::RawSocket raw = { .sock = sock };

    return {
        .source = socket_source::init(raw),
    };
}

<*
 Return the underlying native descriptor as a borrowed integer.
 @return `Borrowed native descriptor.`
*>
fn int TcpListener.fd(&self) => self.source.fd();

<*
 Return the local IP address assigned to this socket.
 @return `Local socket address.`
*>
fn InetAddress? TcpListener.local_address(&self) {
    Socket socket = { .sock = self.source.get().sock };
    return socket.local_address();
}

<*
 Return the local port in host byte order.
 @return `Local port in host byte order.`
*>
fn ushort? TcpListener.local_port(&self) {
    Socket socket = { .sock = self.source.get().sock };
    return socket.local_port();
}

<*
 Close and invalidate the owned socket descriptor and clear its selector association.
*>
fn void? TcpListener.close(&self) {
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
fn void? TcpListener.register(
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
fn void? TcpListener.reregister(
    &self,
    Registry* registry,
    Token token,
    Interest interests
) @dynamic => self.source.reregister(registry, token, interests);

<*
 Remove this socket from its associated registry without closing the socket.
 @param registry : `Registry associated with the target poller.`
*>
fn void? TcpListener.deregister(
    &self,
    Registry* registry
) @dynamic => self.source.deregister(registry);
