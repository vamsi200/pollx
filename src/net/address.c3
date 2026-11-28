module pollx::net::address;

import std::net;

struct SocketAddress {
    InetAddress address;
    ushort port;
    uint scope_id;
}

<*
 Parse a numeric IPv4 address and combine it with a port in host byte order. Return a parsing
 fault for invalid input.
 @param address : `Numeric IPv4 address text.`
 @param port : `Port in host byte order.`
 @return `Parsed IP socket address or a parsing fault.`
*>
fn SocketAddress? ipv4(String address, ushort port) {
    return {
        .address = std::net::ipv4_from_str(address)!,
        .port = port,
    };
}

<*
 Parse a numeric IPv6 address with a port in host byte order and an optional interface scope
 ID.
 @param address : `Numeric IPv6 address text.`
 @param port : `Port in host byte order.`
 @param scope_id : `IPv6 interface scope identifier.`
 @return `Parsed IP socket address or a parsing fault.`
*>
fn SocketAddress? ipv6(
    String address,
    ushort port,
    uint scope_id = 0
) {
    return {
        .address = std::net::ipv6_from_str(address)!,
        .port = port,
        .scope_id = scope_id,
    };
}
