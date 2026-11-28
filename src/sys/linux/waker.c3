module pollx::sys::raw_waker;

import libc;
import pollx::sys::selector;
import pollx::token;
import pollx::interest;

const int EFD_CLOEXEC  = 0x80000;
const int EFD_NONBLOCK = 0x800;

faultdef
    WAKER_CREATE_FAILED, WAKER_WRITE_FAILED, WAKER_READ_FAILED;

<*
 Native Linux eventfd binding for creating a kernel-maintained counter descriptor.
*>
extern fn int eventfd(uint initval, int flags);

struct RawWaker {
    int fd;
}

<*
 Create a nonblocking, close-on-exec eventfd and register it as readable with the selector.
 Close the descriptor if registration fails.
 @param selector : `Native selector to register the descriptor with.`
 @param token : `Caller-defined token returned with readiness events.`
 @return `Owning native waker or a fault.`
*>
fn RawWaker? init(selector::Selector* selector, Token token) {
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

<*
 Increment the eventfd counter, retrying interrupted writes. If the counter is full, reset and
 retry to leave a pending notification.
*>
fn void? RawWaker.wake(&self) {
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

<*
 Drain the eventfd counter; retry on interruption and treat an already empty counter as
 success.
*>
fn void? RawWaker.reset(&self) {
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

<*
 Close and invalidate the eventfd descriptor. Do not race close with a concurrent wake.
*>
fn void RawWaker.close(&self) {
    if (self.fd != -1) {
        libc::close(self.fd);
        self.fd = -1;
    }
}
