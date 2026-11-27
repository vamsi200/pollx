module pollx::net;

import std::net;

struct SocketAddress {
    InetAddress address;
    ushort port;
    uint scope_id;
}

fn SocketAddress? ipv4_address(String address, ushort port) {
    return {
        .address = net::ipv4_from_str(address)!,
        .port = port,
    };
}

fn SocketAddress? ipv6_address(
    String address,
    ushort port,
    uint scope_id = 0
) {
    return {
        .address = net::ipv6_from_str(address)!,
        .port = port,
        .scope_id = scope_id,
    };
}
