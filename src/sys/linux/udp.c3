module pollx::sys;

import std::net;
import std::net::os;
import libc;

extern fn sz sendto(
    NativeSocket sock,
    void* buffer,
    usz len,
    int flags,
    SockAddrPtr address,
    Socklen_t address_len
);

extern fn sz recvfrom(
    NativeSocket sock,
    void* buffer,
    usz len,
    int flags,
    SockAddrPtr address,
    Socklen_t* address_len
);

fn sz? udp_send_to(NativeSocket sock, char[] buffer, SockAddrPtr address, Socklen_t address_len) {
    sz n = sendto(sock, buffer.ptr, buffer.len, MSG_NOSIGNAL, address, address_len);
    if (n < 0) return os::socket_error()~;
    return n;
}

fn sz? udp_recv_from(
    NativeSocket sock,
    char[] buffer,
    SockAddrPtr address,
    Socklen_t* address_len
) {
    sz n = recvfrom(sock, buffer.ptr, buffer.len, 0, address, address_len);
    if (n < 0) return os::socket_error()~;
    return n;
}

fn sz? udp_peek_from(
    NativeSocket sock,
    char[] buffer,
    SockAddrPtr address,
    Socklen_t* address_len
) {
    sz n = recvfrom(sock, buffer.ptr, buffer.len, os::MSG_PEEK, address, address_len);
    if (n < 0) return os::socket_error()~;
    return n;
}
