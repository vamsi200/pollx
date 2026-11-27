module pollx::sys;

import std::net;
import std::net::os;
import std::io;
import libc;

const int SOCK_NONBLOCK = 0x800;
const int SOCK_CLOEXEC  = 0x80000;
const int MSG_NOSIGNAL  = 0x4000;

extern fn NativeSocket accept4(
    NativeSocket socket,
    SockAddrPtr address,
    Socklen_t* address_len,
    int flags
);

fn NativeSocket? socket_init(AIFamily family, AISockType type, AIProtocol protocol) {
    NativeSocket sock = os::socket(
        family,
        (AISockType)((int)type | SOCK_NONBLOCK | SOCK_CLOEXEC),
        protocol
    );

    if (!sock.is_valid()) return os::socket_error()~;

    return sock;
}

fn NativeSocket? socket_accept(NativeSocket listener, SockAddrPtr address, Socklen_t* address_len) {
    NativeSocket sock = accept4(listener, address, address_len, SOCK_NONBLOCK | SOCK_CLOEXEC);

    if (!sock.is_valid()) return os::socket_error()~;

    return sock;
}

fn void? socket_connect(NativeSocket sock, SockAddrPtr address, Socklen_t address_len) {
    if (os::connect(sock, address, address_len) == 0) return;
    if (net::last_error_is_delayed_connect()) return;

    return os::socket_error()~;
}

fn void? socket_bind(NativeSocket sock, SockAddrPtr address, Socklen_t address_len) {
    if (os::bind(sock, address, address_len) == -1) return os::socket_error()~;
}

fn void? socket_listen(NativeSocket sock, int backlog) {
    if (os::listen(sock, backlog) == -1) return os::socket_error()~;
}

fn sz? socket_read(NativeSocket sock, char[] buffer) {
    sz n = libc::recv(sock, buffer.ptr, buffer.len, 0);
    if (n < 0) return os::socket_error()~;

    return n;
}

fn sz? socket_write(NativeSocket sock, char[] buffer) {
    sz n = libc::send(sock, buffer.ptr, buffer.len, MSG_NOSIGNAL);

    if (n < 0) return os::socket_error()~;

    return n;
}

fn void? socket_check_connection(NativeSocket sock) {
    fault err = net::check_for_socket_connect_error(sock);
    if (err) return err~;
}

struct RawSocket {
    NativeSocket sock;
}

fn int RawSocket.fd(&self) => (int)self.sock;
fn sz? RawSocket.read(&self, char[] buffer) => socket_read(self.sock, buffer);
fn sz? RawSocket.write(&self, char[] buffer) => socket_write(self.sock, buffer);

fn void? RawSocket.close(&self) {
    if (!self.sock.is_valid()) return;

    NativeSocket sock = self.sock;
    self.sock = (NativeSocket)-1;

    sock.close()!;
}
