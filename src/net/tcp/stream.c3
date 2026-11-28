module pollx::net::tcp;

import pollx::poll;
import pollx::source;
import pollx::net::socket_source;
import pollx::sys::socket;
import std::net;
import std::net::os;
import pollx::token;
import pollx::interest;

struct TcpStream (Source) {
    SocketSource source;
}

<*
 Resolve host and port and initiate a nonblocking TCP connection. A returned stream may still
 be connecting; wait for readiness and check_connection().
 @param host : `Host name or numeric IP address to resolve.`
 @param port : `Local or peer port in host byte order; zero may request an ephemeral local port when binding.`
 @return `Owning nonblocking TCP socket or a fault.`
*>
fn TcpStream? connect(String host, int port) {
    AddrInfo* ai = std::net::addrinfo(
        host,
        port,
        os::AF_UNSPEC,
        os::SOCK_STREAM
    )!;

    defer os::freeaddrinfo(ai);

    return connect_to(ai);
}

<*
 Try the supplied address-info chain until connection initiation succeeds. The address-info
 chain remains owned by the caller.
 @param ai : `Address-info entry or chain supplied by the caller.`
 @return `Owning nonblocking TCP socket or a fault.`
*>
fn TcpStream? connect_to(AddrInfo* ai) {
    fault last_error = std::net::GENERAL_ERROR;

    while (ai) {
        TcpStream? stream = connect_candidate(ai);

        if (catch err = stream) {
            last_error = err;
            ai = ai.ai_next;
            continue;
        }

        return stream;
    }

    return last_error~;
}

<*
 Create a TCP socket and attempt nonblocking connection to one address candidate. Close the
 descriptor if connection initiation fails.
 @param ai : `Address-info entry or chain supplied by the caller.`
 @return `Owning nonblocking TCP socket or a fault.`
*>
fn TcpStream? connect_candidate(AddrInfo* ai) @private {
    NativeSocket sock = sys::socket::init(
        ai.ai_family,
        ai.ai_socktype,
        ai.ai_protocol
    )!;

    defer catch (void)sock.close();

    sys::socket::connect(
        sock,
        ai.ai_addr,
        ai.ai_addrlen
    )!;

    sys::socket::RawSocket raw = { .sock = sock };

    return {
        .source = socket_source::init(raw),
    };
}

<*
 Read available bytes into buffer without blocking. A return of zero means stream EOF for a
 nonempty buffer; WOULD_BLOCK means no bytes are currently available.
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @return `Number of bytes read.`
*>
fn sz? TcpStream.read(&self, char[] buffer) {
    return self.source.@io(
        self.source.get().read(buffer)
    );
}

<*
 Write bytes without blocking. A successful write may consume only part of the buffer; the
 caller must handle the remaining bytes.
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @return `Number of bytes written.`
*>
fn sz? TcpStream.write(&self, char[] buffer) {
    return self.source.@io(
        self.source.get().write(buffer)
    );
}

<*
 Inspect available stream bytes without consuming the data. Return a byte count or a socket
 fault.
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @return `Number of bytes inspected.`
*>
fn sz? TcpStream.peek(&self, char[] buffer) {
    Socket socket = { .sock = self.source.get().sock };

    return self.source.@io(socket.peek(buffer));
}

<*
 Shut down the selected direction of the connected stream without closing the descriptor.
 @param how : `Stream direction to shut down.`
*>
fn void? TcpStream.shutdown(
    &self,
    SocketShutdownHow how
) {
    Socket socket = { .sock = self.source.get().sock };
    return socket.shutdown(how);
}

<*
 Inspect the pending socket error after connection readiness to detect asynchronous connection
 failure.
*>
fn void? TcpStream.check_connection(&self) {
    return sys::socket::check_connection(
        self.source.get().sock
    );
}

<*
 Return the local IP address assigned to this socket.
 @return `Local socket address.`
*>
fn InetAddress? TcpStream.local_address(&self) {
    Socket socket = { .sock = self.source.get().sock };
    return socket.local_address();
}

<*
 Return the local port in host byte order.
 @return `Local port in host byte order.`
*>
fn ushort? TcpStream.local_port(&self) {
    Socket socket = { .sock = self.source.get().sock };
    return socket.local_port();
}

<*
 Return the connected peer's IP address.
 @return `Peer socket address.`
*>
fn InetAddress? TcpStream.peer_address(&self) {
    Socket socket = { .sock = self.source.get().sock };
    return socket.peer_address();
}

<*
 Return the connected peer's port in host byte order.
 @return `Peer port in host byte order.`
*>
fn ushort? TcpStream.peer_port(&self) {
    Socket socket = { .sock = self.source.get().sock };
    return socket.peer_port();
}

<*
 Enable or disable the TCP keepalive socket option.
 @param enabled : `Whether to enable the socket option.`
*>
fn void? TcpStream.set_keepalive(&self, bool enabled) {
    Socket socket = { .sock = self.source.get().sock };
    return socket.set_keepalive(enabled);
}

<*
 Return whether TCP keepalive is enabled.
 @return `Current option state or a fault.`
*>
fn bool? TcpStream.get_keepalive(&self) {
    Socket socket = { .sock = self.source.get().sock };
    return socket.get_keepalive();
}

<*
 Return the underlying native descriptor as a borrowed integer.
 @return `Borrowed native descriptor.`
*>
fn int TcpStream.fd(&self) => self.source.fd();

<*
 Close and invalidate the owned socket descriptor and clear its selector association.
*>
fn void? TcpStream.close(&self) {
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
fn void? TcpStream.register(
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
fn void? TcpStream.reregister(
    &self,
    Registry* registry,
    Token token,
    Interest interests
) @dynamic => self.source.reregister(registry, token, interests);

<*
 Remove this socket from its associated registry without closing the socket.
 @param registry : `Registry associated with the target poller.`
*>
fn void? TcpStream.deregister(
    &self,
    Registry* registry
) @dynamic => self.source.deregister(registry);
