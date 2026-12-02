module pollx::net::socket_source @private;

import pollx::io_source @public;
import pollx::sys::socket @public;

alias SocketSource = IoSource{sys::socket::RawSocket};

<*
 Wrap an owning native socket in a SocketSource with no selector association. Ownership of the
 descriptor is transferred to the returned value.
 @param socket : `Owning native socket transferred into the source wrapper.`
 @return `Unregistered owning socket source.`
*>
fn SocketSource init(sys::socket::RawSocket socket) {
    return io_source::init{sys::socket::RawSocket}(socket);
}