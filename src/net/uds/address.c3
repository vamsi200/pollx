module pollx::net;

import pollx::sys;

struct UnixAddress {
    sys::UnixAddress inner;
}

fn UnixAddress? unix_address(String path) {
    return {
        .inner = sys::unix_address(path)!,
    };
}

fn UnixAddress? unix_abstract_address(char[] name) {
    return {
        .inner = sys::unix_abstract_address(name)!,
    };
}
