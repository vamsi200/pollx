module pollx::sys::unix_socket @private;

import pollx::net::unix_address;

import std::net;
import std::net::os;
import pollx::sys::socket @public;

const usz UNIX_PATH_MAX    = 108;
const usz UNIX_PATH_OFFSET = 2;

struct UnixSockAddr {
    ushort family;
    char[UNIX_PATH_MAX] path;
}

struct RawUnixAddress {
    UnixSockAddr addr;
    Socklen_t len;
}

<*
 Build a native AF_UNIX filesystem address. Reject empty paths, embedded NUL bytes, and paths
 longer than 107 bytes; include the terminating NUL in the address length.
 @param path : `Filesystem socket path.`
 @return `Native Unix address or socket descriptor, as indicated by the return type.`
*>
fn RawUnixAddress? from_path(String path) {
    if (path.len == 0) return unix_address::UNIX_PATH_EMPTY~;
    if (path.len >= UNIX_PATH_MAX) return unix_address::UNIX_PATH_TOO_LONG~;

    RawUnixAddress address;
    address.addr.family = (ushort)os::AF_UNIX;

    foreach (i, ch : path) {
        if (ch == 0) return unix_address::UNIX_PATH_INVALID~;
        address.addr.path[i] = ch;
    }

    address.len = (Socklen_t)(UNIX_PATH_OFFSET + path.len + 1);

    return address;
}

<*
 Build a Linux abstract AF_UNIX address. Prefix the name with a NUL byte and preserve all name
 bytes, including embedded NULs. Reject empty or oversized names.
 @param name : `Abstract address name bytes.`
 @return `Native Unix address or socket descriptor, as indicated by the return type.`
*>
fn RawUnixAddress? from_abstract(char[] name) {
    if (name.len == 0) return unix_address::UNIX_PATH_EMPTY~;
    if (name.len >= UNIX_PATH_MAX) return unix_address::UNIX_PATH_TOO_LONG~;

    RawUnixAddress address;
    address.addr.family = (ushort)os::AF_UNIX;

    foreach (i, ch : name) {
        address.addr.path[i + 1] = ch;
    }

    address.len = (Socklen_t)(UNIX_PATH_OFFSET + name.len + 1);

    return address;
}

<*
 Borrow a pointer to the native sockaddr_un for system calls.
 @return `Pointer to the native storage.`
*>
fn SockAddrPtr RawUnixAddress.ptr(&self) => (SockAddrPtr)&self.addr;

<*
 Create a nonblocking, close-on-exec AF_UNIX socket of the requested type.
 @param type : `Native socket type.`
 @return `Native Unix address or socket descriptor, as indicated by the return type.`
*>
fn NativeSocket? init(AISockType type) => sys::socket::init(os::AF_UNIX, type, (AIProtocol)0);

<*
 Bind a borrowed Unix socket to the supplied native address without closing the descriptor on
 failure.
 @param sock : `Borrowed native socket descriptor.`
 @param address : `Address value or native address buffer used by the operation.`
*>
fn void? bind(
    NativeSocket sock,
    RawUnixAddress* address
) {
    if (address.len > (Socklen_t)UnixSockAddr::size) return unix_address::INVALID_UNIX_ADDRESS_LENGTH~;
    return sys::socket::bind(sock, address.ptr(), address.len);
}

<*
 Attempt to connect a borrowed Unix socket to the supplied native address. Propagate native
 socket faults.
 @param sock : `Borrowed native socket descriptor.`
 @param address : `Address value or native address buffer used by the operation.`
*>
fn void? connect(NativeSocket sock, RawUnixAddress* address) {
    if (address.len > (Socklen_t)UnixSockAddr::size) return unix_address::INVALID_UNIX_ADDRESS_LENGTH~;
    if (os::connect(sock, address.ptr(), address.len) == 0) return;
    return os::socket_error()~;
}

<*
 Create two connected nonblocking, close-on-exec AF_UNIX sockets. The caller owns both
 descriptors.
 @param type : `Native socket type.`
 @return `Two connected owning socket endpoints.`
*>
fn NativeSocket[2]? pair(AISockType type) {
    NativeSocket[2] sockets;

    int result = (int)os::socketpair(
        os::AF_UNIX,
        (AISockType)((int)type | sys::socket::SOCK_NONBLOCK | sys::socket::SOCK_CLOEXEC),
        (AIProtocol)0,
        &sockets
    );

    if (result == -1) return os::socket_error()~;

    return sockets;
}

<*
 Retrieve the native local Unix socket address and its actual length.
 @param sock : `Borrowed native socket descriptor.`
 @return `Local socket address.`
*>
fn RawUnixAddress? local_address(NativeSocket sock) {
    RawUnixAddress address;
    address.len = (Socklen_t)UnixSockAddr::size;

    if (os::getsockname(sock, address.ptr(), &address.len) == -1) return os::socket_error()~;

    return address;
}

<*
 Retrieve the native connected peer Unix socket address and its actual length.
 @param sock : `Borrowed native socket descriptor.`
 @return `Peer socket address.`
*>
fn RawUnixAddress? peer_address(NativeSocket sock) {
    RawUnixAddress address;
    address.len = (Socklen_t)UnixSockAddr::size;

    if (os::getpeername(sock, address.ptr(), &address.len) == -1) return os::socket_error()~;

    return address;
}
