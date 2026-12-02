module pollx::net::udp;

import pollx::poll;
import pollx::source;
import pollx::net::socket_source @public;
import pollx::io_source @public;
import pollx::sys::socket @public;
import std::net;
import std::net::os;
import pollx::token;
import pollx::interest;
import pollx::sys::datagram @public;

struct UdpSocket (Source) {
    SocketSource source;
}

faultdef INVALID_DATAGRAM_ADDRESS_LENGTH;

struct DatagramAddress {
    ulong[16] storage;
    Socklen_t len;
}

<*
 Borrow the native address storage for socket calls. The associated len field records the
 native address length.
 @return `Pointer to the native storage.`
*>
fn SockAddrPtr DatagramAddress.ptr(&self) => (SockAddrPtr)&self.storage;

<*
 Resolve host and port and bind a nonblocking UDP socket to the first usable address
 candidate. The caller owns the returned socket.
 @param host : `Host name or numeric IP address to resolve.`
 @param port : `Local or peer port in host byte order; zero may request an ephemeral local port when binding.`
 @return `Owning nonblocking UDP socket or a fault.`
*>
fn UdpSocket? bind(String host, int port) {
    AddrInfo* ai = std::net::addrinfo(host, port, os::AF_UNSPEC, os::SOCK_DGRAM)!;

    defer os::freeaddrinfo(ai);

    return bind_to(ai);
}

<*
 Try each supplied address-info candidate until UDP bind succeeds. The address-info chain
 remains owned by the caller.
 @param ai : `Address-info entry or chain supplied by the caller.`
 @return `Owning nonblocking UDP socket or a fault.`
*>
fn UdpSocket? bind_to(AddrInfo* ai) {
    fault last_error = std::net::GENERAL_ERROR;

    while (ai) {
        UdpSocket? socket = bind_candidate(ai);

        if (catch err = socket) {
            last_error = err;
            ai = ai.ai_next;
            continue;
        }

        return socket;
    }

    return last_error~;
}

<*
 Create and bind one nonblocking UDP socket; release its descriptor if binding fails.
 @param ai : `Address-info entry or chain supplied by the caller.`
 @return `Owning nonblocking UDP socket or a fault.`
*>
fn UdpSocket? bind_candidate(AddrInfo* ai) @private {
    NativeSocket sock = sys::socket::init(ai.ai_family, ai.ai_socktype, ai.ai_protocol)!;

    defer catch (void)sock.close();

    sys::socket::bind(sock, ai.ai_addr, ai.ai_addrlen)!;

    sys::socket::RawSocket raw = { .sock = sock };

    return {
        .source = socket_source::init(raw),
    };
}

<*
 Associate the UDP socket with the supplied peer address.
 @param ai : `Address-info entry or chain supplied by the caller.`
*>
fn void? UdpSocket.connect(&self, AddrInfo* ai) {
    return sys::socket::connect(self.source.get().sock, ai.ai_addr, ai.ai_addrlen);
}

<*
 Send one datagram to the connected peer without blocking. The returned count is the number of
 bytes sent.
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @return `Number of bytes sent.`
*>
fn sz? UdpSocket.send(&self, char[] buffer) {
    return self.source.@io(self.source.get().write(buffer));
}

<*
 Receive one datagram without blocking. A zero-byte datagram is valid; an empty queue returns
 WOULD_BLOCK. Excess bytes may be truncated if the buffer is too small.
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @return `Number of bytes received.`
*>
fn sz? UdpSocket.recv(&self, char[] buffer) {
    return self.source.@io(self.source.get().read(buffer));
}

<*
 Send one datagram to the supplied destination address without connecting the socket.
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @param address : `Address value or native address buffer used by the operation.`
 @return `Number of bytes sent.`
*>
fn sz? UdpSocket.send_to(&self, char[] buffer, DatagramAddress* address) {
    if (address.len == 0 || address.len > (Socklen_t)ulong[16]::size) {
        return INVALID_DATAGRAM_ADDRESS_LENGTH~;
    }

    return self.source.@io(
        datagram::send_to(self.source.get().sock, buffer, address.ptr(), address.len)
    );
}

<*
 Send a datagram to the first supplied address-info entry without changing the socket peer.
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @param ai : `Address-info entry or chain supplied by the caller.`
 @return `Number of bytes sent.`
*>
fn sz? UdpSocket.send_to_addrinfo(&self, char[] buffer, AddrInfo* ai) {
    return self.source.@io(
        datagram::send_to(self.source.get().sock, buffer, ai.ai_addr, ai.ai_addrlen)
    );
}

<*
 Receive one datagram and populate the supplied sender address. A zero-length datagram is
 valid; an empty queue returns WOULD_BLOCK.
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @param address : `Address value or native address buffer used by the operation.`
 @return `Number of bytes received.`
*>
fn sz? UdpSocket.recv_from(&self, char[] buffer, DatagramAddress* address) {
    *address = { };
    address.len = (Socklen_t)(address.storage.len * ulong::size);

    return self.source.@io(
        datagram::recv_from(self.source.get().sock, buffer, address.ptr(), &address.len)
    );
}

<*
 Inspect the next datagram without consuming the data. Return a byte count or a socket fault.
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @return `Number of bytes inspected.`
*>
fn sz? UdpSocket.peek(&self, char[] buffer) {
    Socket socket = {
        .sock = self.source.get().sock,
    };

    return self.source.@io(socket.peek(buffer));
}

<*
 Inspect the next datagram and its sender address without consuming the datagram.
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @param address : `Address value or native address buffer used by the operation.`
 @return `Number of bytes inspected.`
*>
fn sz? UdpSocket.peek_from(&self, char[] buffer, DatagramAddress* address) {
    *address = { };
    address.len = (Socklen_t)(address.storage.len * ulong::size);

    return self.source.@io(
        datagram::peek_from(self.source.get().sock, buffer, address.ptr(), &address.len)
    );
}

<*
 Return the local IP address assigned to this socket.
 @return `Local socket address.`
*>
fn InetAddress? UdpSocket.local_address(&self) {
    Socket socket = {
        .sock = self.source.get().sock,
    };

    return socket.local_address();
}

<*
 Return the local port in host byte order.
 @return `Local port in host byte order.`
*>
fn ushort? UdpSocket.local_port(&self) {
    Socket socket = {
        .sock = self.source.get().sock,
    };

    return socket.local_port();
}

<*
 Return the connected peer's IP address.
 @return `Peer socket address.`
*>
fn InetAddress? UdpSocket.peer_address(&self) {
    Socket socket = {
        .sock = self.source.get().sock,
    };

    return socket.peer_address();
}

<*
 Return the connected peer's port in host byte order.
 @return `Peer port in host byte order.`
*>
fn ushort? UdpSocket.peer_port(&self) {
    Socket socket = {
        .sock = self.source.get().sock,
    };

    return socket.peer_port();
}

<*
 Enable or disable the UDP broadcast socket option.
 @param enabled : `Whether to enable the socket option.`
*>
fn void? UdpSocket.set_broadcast(&self, bool enabled) {
    Socket socket = {
        .sock = self.source.get().sock,
    };

    return socket.set_broadcast(enabled);
}

<*
 Return whether the UDP broadcast socket option is enabled.
 @return `Current option state or a fault.`
*>
fn bool? UdpSocket.get_broadcast(&self) {
    Socket socket = {
        .sock = self.source.get().sock,
    };

    return socket.get_broadcast();
}

<*
 Enable or disable the socket address-reuse option.
 @param enabled : `Whether to enable the socket option.`
*>
fn void? UdpSocket.set_reuseaddr(&self, bool enabled) {
    Socket socket = {
        .sock = self.source.get().sock,
    };

    return socket.set_reuseaddr(enabled);
}

<*
 Return whether the socket address-reuse option is enabled.
 @return `Current option state or a fault.`
*>
fn bool? UdpSocket.get_reuseaddr(&self) {
    Socket socket = {
        .sock = self.source.get().sock,
    };

    return socket.get_reuseaddr();
}

<*
 Return the underlying native descriptor as a borrowed integer.
 @return `Borrowed native descriptor.`
*>
fn int UdpSocket.fd(&self) => self.source.fd();

<*
 Close and invalidate the owned socket descriptor and clear its selector association.
*>
fn void? UdpSocket.close(&self) {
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
fn void? UdpSocket.register(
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
fn void? UdpSocket.reregister(
    &self,
    Registry* registry,
    Token token,
    Interest interests
) @dynamic => self.source.reregister(registry, token, interests);

<*
 Remove this socket from its associated registry without closing the socket.
 @param registry : `Registry associated with the target poller.`
*>
fn void? UdpSocket.deregister(
    &self,
    Registry* registry
) @dynamic => self.source.deregister(registry);
