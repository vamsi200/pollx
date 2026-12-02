module pollx::sys::datagram @private;

import std::net;
import std::net::os;
import pollx::sys::socket @public;

<*
 Native sendto binding for a datagram and its destination address.
*>
extern fn sz sendto(
    NativeSocket sock,
    void* buffer,
    usz len,
    int flags,
    SockAddrPtr address,
    Socklen_t address_len
);

<*
 Native recvfrom binding for a datagram and optional sender address.
*>
extern fn sz recvfrom(
    NativeSocket sock,
    void* buffer,
    usz len,
    int flags,
    SockAddrPtr address,
    Socklen_t* address_len
);

<*
 Send one datagram to the native destination address without generating SIGPIPE. Return the
 number of bytes sent or a socket fault.
 @param sock : `Borrowed native socket descriptor.`
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @param address : `Address value or native address buffer used by the operation.`
 @param address_len : `Native address length in bytes, or a pointer to the in/out length.`
 @return `Number of bytes sent.`
*>
fn sz? send_to(NativeSocket sock, char[] buffer, SockAddrPtr address, Socklen_t address_len) {
    sz n = sendto(sock, buffer.ptr, buffer.len, sys::socket::MSG_NOSIGNAL, address, address_len);
    if (n < 0) return os::socket_error()~;
    return n;
}

<*
 Receive one datagram and fill the supplied sender address and address length. A zero-byte
 datagram is a valid message.
 @param sock : `Borrowed native socket descriptor.`
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @param address : `Address value or native address buffer used by the operation.`
 @param address_len : `Native address length in bytes, or a pointer to the in/out length.`
 @return `Number of bytes received.`
*>
fn sz? recv_from(
    NativeSocket sock,
    char[] buffer,
    SockAddrPtr address,
    Socklen_t* address_len
) {
    sz n = recvfrom(sock, buffer.ptr, buffer.len, 0, address, address_len);
    if (n < 0) return os::socket_error()~;
    return n;
}

<*
 Inspect the next datagram and its sender address using MSG_PEEK, without removing it from the
 receive queue.
 @param sock : `Borrowed native socket descriptor.`
 @param buffer : `Buffer containing bytes to send or space for received bytes.`
 @param address : `Address value or native address buffer used by the operation.`
 @param address_len : `Native address length in bytes, or a pointer to the in/out length.`
 @return `Number of bytes inspected.`
*>
fn sz? peek_from(
    NativeSocket sock,
    char[] buffer,
    SockAddrPtr address,
    Socklen_t* address_len
) {
    sz n = recvfrom(sock, buffer.ptr, buffer.len, os::MSG_PEEK, address, address_len);
    if (n < 0) return os::socket_error()~;
    return n;
}
