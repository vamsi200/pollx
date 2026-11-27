module pollx::sys;

import libc;
import token;
import interest;

const int EFD_CLOEXEC  = 0x80000;
const int EFD_NONBLOCK = 0x800;

faultdef
    WAKER_CREATE_FAILED, WAKER_WRITE_FAILED, WAKER_READ_FAILED;

extern fn int eventfd(uint initval, int flags);

struct Waker {
    int fd;
}

fn Waker? waker_init(Selector* selector, Token token) {
    int fd = eventfd(0, EFD_CLOEXEC | EFD_NONBLOCK);

    if (fd == -1) {
        return WAKER_CREATE_FAILED~;
    }

    defer catch libc::close(fd);

    selector.register(fd, token, interest::READABLE)!;

    return {
        .fd = fd,
    };
}

fn void? Waker.wake(&self) {
    ulong value = 1;

    while (true) {
        sz n = libc::write(self.fd, &value, ulong::size);

        if (n == ulong::size) {
            return;
        }

        if (n == -1) {
            int err = libc::errno();

            if (err == 4) {
                continue;
            }

            if (err == 11) {
                self.reset()!;
                continue;
            }
        }

        return WAKER_WRITE_FAILED~;
    }
}

fn void? Waker.reset(&self) {
    ulong value = 0;

    while (true) {
        sz n = libc::read(self.fd, &value, ulong::size);

        if (n == ulong::size) {
            return;
        }

        if (n == -1) {
            int err = libc::errno();

            if (err == 4) {
                continue;
            }

            if (err == 11) {
                return;
            }
        }

        return WAKER_READ_FAILED~;
    }
}

fn void Waker.close(&self) {
    if (self.fd != -1) {
        libc::close(self.fd);
        self.fd = -1;
    }
}
