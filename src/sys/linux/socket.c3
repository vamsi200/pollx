module pollx::sys::socket @private;

import std::net;
import std::net::os;
import libc;

const int SOCK_NONBLOCK = 0x800;
const int SOCK_CLOEXEC  = 0x80000;
const int MSG_NOSIGNAL  = 0x4000;

<*
 Native Linux accept4 binding; accepts a connection and applies socket flags atomically.
*>
extern fn NativeSocket accept4(
    NativeSocket socket,
    SockAddrPtr address,
    Socklen_t* address_len,
    int flags
);

<*
 Create a nonblocking, close-on-exec socket for the specified address family, socket type and
 protocol. The caller owns the returned descriptor.
 @param family : `Native address family.`
 @param type : `Native socket type.`
 @param protocol : `Native socket protocol.`
 @return `Newly created native socket descriptor or a fault.`
*>
fn NativeSocket? init(AIFamily family, AISockType type, AIProtocol protocol) {
    NativeSocket sock = os::socket(
        family,
        (AISockType)((int)type | SOCK_NONBLOCK | SOCK_CLOEXEC),
        protocol
    );

    if (!sock.is_valid()) return os::socket_error()~;

    return sock;
}

<*
 Accept a pending connection with nonblocking and close-on-exec flags. The returned descriptor
 is owned by the caller; an empty accept queue returns a native socket fault.
 @param listener : `Listening native socket descriptor.`
 @param address : `Address value or native address buffer used by the operation.`
 @param address_len : `Native address length in bytes, or a pointer to the in/out length.`
 @return `Newly accepted socket or a fault.`
*>
fn NativeSocket? accept(NativeSocket listener, SockAddrPtr address, Socklen_t* address_len) {
    NativeSocket sock = accept4(listener, address, address_len, SOCK_NONBLOCK | SOCK_CLOEXEC);

    if (!sock.is_valid()) return os::socket_error()~;

    return sock;
}

<*
 Initiate a native nonblocking connection. An in-progress connection is treated as successful
 initiation; readiness and check_connection() determine completion.
 @param sock : `Borrowed native socket descriptor.`
 @param address : `Address value or native address buffer used by the operation.`
 @param address_len : `Native address length in bytes, or a pointer to the in/out length.`
*>
fn void? connect(NativeSocket sock, SockAddrPtr address, Socklen_t address_len) {
    if (os::connect(sock, address, address_len) == 0) return;
    if (std::net::last_error_is_delayed_connect()) return;

    return os::socket_error()~;
}

<*
 Bind the borrowed socket descriptor to the supplied native address. This function does not
 close the descriptor on failure.
 @param sock : `Borrowed native socket descriptor.`
 @param address : `Address value or native address buffer used by the operation.`
 @param address_len : `Native address length in bytes, or a pointer to the in/out length.`
*>
fn void? bind(NativeSocket sock, SockAddrPtr address, Socklen_t address_len) {
    if (os::bind(sock, address, address_len) == -1) return os::socket_error()~;
}

<*
 Mark the borrowed stream socket as listening with the specified backlog.
 @param sock : `Borrowed native socket descriptor.`
 @param backlog : `Requested maximum pending connection backlog.`
*>
fn void? listen(NativeSocket sock, int backlog) {
    if (os::listen(sock, backlog) == -1) return os::socket_error()~;
}

<*
 Receive up to the length of buffer bytes from the borrowed socket and translate native errors
 into C3 faults.
 @param sock : `Borrowed native socket descriptor.`
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @return `Number of bytes read.`
*>
fn sz? read(NativeSocket sock, char[] buffer) {
    sz n = libc::recv(sock, buffer.ptr, buffer.len, 0);
    if (n < 0) return os::socket_error()~;

    return n;
}

<*
 Send bytes through the borrowed socket with MSG_NOSIGNAL. The returned count may be smaller
 than the supplied buffer.
 @param sock : `Borrowed native socket descriptor.`
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @return `Number of bytes written.`
*>
fn sz? write(NativeSocket sock, char[] buffer) {
    sz n = libc::send(sock, buffer.ptr, buffer.len, MSG_NOSIGNAL);

    if (n < 0) return os::socket_error()~;

    return n;
}

<*
 Check the pending socket error to determine whether connection establishment succeeded.
 @param sock : `Borrowed native socket descriptor.`
*>
fn void? check_connection(NativeSocket sock) {
    fault err = std::net::check_for_socket_connect_error(sock);
    if (err) return err~;
}

struct RawSocket {
    NativeSocket sock;
}

<*
 Return the native descriptor; -1 denotes an invalidated socket.
 @return `Borrowed native descriptor.`
*>
fn int RawSocket.fd(&self) => (int)self.sock;

<*
 Receive bytes from the owned socket without blocking, returning the number of bytes received.
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @return `Number of bytes read.`
*>
fn sz? RawSocket.read(&self, char[] buffer) => read(self.sock, buffer);

<*
 Send bytes from the supplied buffer without blocking or generating SIGPIPE.
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @return `Number of bytes written.`
*>
fn sz? RawSocket.write(&self, char[] buffer) => write(self.sock, buffer);

<*
 Invalidate the stored descriptor and close the original socket.
*>
fn void? RawSocket.close(&self) {
    if (!self.sock.is_valid()) return;

    NativeSocket sock = self.sock;
    self.sock = (NativeSocket)-1;

    sock.close()!;
}
