module pollx::net;

import pollx;
import pollx::event;
import token;
import interest;

struct UdpSocket (Source) {
    SocketSource source;
}

fn void? UdpSocket.register(
    &self,
    Registry* registry,
    Token token,
    Interest interests
) @dynamic => self.source.register(registry, token, interests);

fn void? UdpSocket.reregister(
    &self,
    Registry* registry,
    Token token,
    Interest interests
) @dynamic => self.source.reregister(registry, token, interests);

fn void? UdpSocket.deregister(
    &self,
    Registry* registry
) @dynamic => self.source.deregister(registry);
