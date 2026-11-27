module pollx::net;

import pollx::sys;
import pollx::io_source;

alias SocketSource = IoSource {sys::RawSocket};

fn SocketSource socket_source_init(sys::RawSocket socket) {
    return io_source::io_source_init{sys::RawSocket}(socket);
}
