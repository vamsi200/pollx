module pollx::sys;

import std::net;
import std::net::os;
import libc;

const usz UNIX_PATH_MAX    = 108;
const usz UNIX_PATH_OFFSET = 2;

faultdef
    UNIX_PATH_TOO_LONG, UNIX_PATH_EMPTY, UNIX_PATH_INVALID;

struct UnixSockAddr {
    ushort family;
    char[UNIX_PATH_MAX] path;
}

struct UnixAddress {
    UnixSockAddr addr;
    Socklen_t len;
}

fn UnixAddress? unix_address(String path) {
    if (path.len == 0) return UNIX_PATH_EMPTY~;
    if (path.len >= UNIX_PATH_MAX) return UNIX_PATH_TOO_LONG~;

    UnixAddress address;
    address.addr.family = (ushort)os::AF_UNIX;

    foreach (i, ch : path) {
        if (ch == 0) return UNIX_PATH_INVALID~;
        address.addr.path[i] = ch;
    }

    address.len = (Socklen_t)(UNIX_PATH_OFFSET + path.len + 1);

    return address;
}

fn UnixAddress? unix_abstract_address(char[] name) {
    if (name.len == 0) return UNIX_PATH_EMPTY~;
    if (name.len >= UNIX_PATH_MAX) return UNIX_PATH_TOO_LONG~;

    UnixAddress address;
    address.addr.family = (ushort)os::AF_UNIX;

    foreach (i, ch : name) {
        address.addr.path[i + 1] = ch;
    }

    address.len = (Socklen_t)(UNIX_PATH_OFFSET + name.len + 1);

    return address;
}

fn SockAddrPtr UnixAddress.ptr(&self) => (SockAddrPtr)&self.addr;

fn NativeSocket? unix_socket(AISockType type) {
    return socket_init(os::AF_UNIX, type, (AIProtocol)0);
}

fn void? unix_bind(NativeSocket sock, UnixAddress* address) {
    return socket_bind(sock, address.ptr(), address.len);
}

fn void? unix_connect(NativeSocket sock, UnixAddress* address) {
    if (os::connect(sock, address.ptr(), address.len) == 0) return;
    return os::socket_error()~;
}

fn NativeSocket[2]? unix_socket_pair(AISockType type) {
    NativeSocket[2] sockets;

    int result = (int)os::socketpair(
        os::AF_UNIX,
        (AISockType)((int)type | SOCK_NONBLOCK | SOCK_CLOEXEC),
        (AIProtocol)0,
        &sockets
    );

    if (result == -1) return os::socket_error()~;

    return sockets;
}

fn UnixAddress? unix_local_address(NativeSocket sock) {
    UnixAddress address;
    address.len = (Socklen_t)UnixSockAddr::size;

    if (os::getsockname(sock, address.ptr(), &address.len) == -1) return os::socket_error()~;

    return address;
}

fn UnixAddress? unix_peer_address(NativeSocket sock) {
    UnixAddress address;
    address.len = (Socklen_t)UnixSockAddr::size;

    if (os::getpeername(sock, address.ptr(), &address.len) == -1) return os::socket_error()~;

    return address;
}
