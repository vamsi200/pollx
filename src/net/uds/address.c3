module pollx::net::unix_address;

import pollx::sys::unix_socket @public;

faultdef UNIX_PATH_TOO_LONG, UNIX_PATH_EMPTY, UNIX_PATH_INVALID, INVALID_UNIX_ADDRESS_LENGTH;

struct UnixAddress {
    unix_socket::RawUnixAddress inner;
}

<*
 Construct a Unix filesystem address without creating a socket. Reject empty paths, embedded
 NUL bytes and paths exceeding the native limit.
 @param path : `Filesystem socket path.`
 @return `Constructed Unix address or an address validation fault.`
*>
fn UnixAddress? from_path(String path) {
    return {
        .inner = unix_socket::from_path(path)!,
    };
}

<*
 Construct a Linux abstract Unix address without touching the filesystem. Name bytes,
 including NUL bytes, contribute to the address identity.
 @param name : `Abstract address name bytes.`
 @return `Constructed Unix address or an address validation fault.`
*>
fn UnixAddress? from_abstract(char[] name) {
    return {
        .inner = unix_socket::from_abstract(name)!,
    };
}
