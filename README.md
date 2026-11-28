
# Pollx

Pollx is a lightweight, low-level, readiness-based non-blocking I/O library written in [C3](https://c3-lang.org/).

Inspired by [Mio](https://github.com/tokio-rs/mio), Pollx provides the foundational components required to build event-driven network applications, event loops, asynchronous runtimes, and other networking infrastructure in C3.

## Features

- Readiness-based I/O polling.
- Edge-triggered event notifications.
- TCP listeners and streams.
- UDP sockets with IPv4 and IPv6 support.
- Unix domain stream and datagram sockets.
- Filesystem and abstract Unix socket addresses.
- Unix socket pairs.
- Registration of arbitrary file descriptors through `SourceFd`.
- Cross-thread wakeup notifications.
- Configurable event buffer capacity.
- Explicit resource and memory management.
- Non-blocking socket operations.
- No external runtime dependencies.

## Platform Support

| Platform | Backend | Status |
|----------|---------|--------|
| Linux | epoll | Supported |
| macOS | kqueue | Not implemented |
| Windows | — | Not implemented |
| BSD | kqueue | Not implemented |

Linux is currently the primary development and testing platform.

## Core Components

| Component | Description |
|-----------|-------------|
| `Poll` | Waits for readiness notifications from registered I/O sources. |
| `Registry` | Registers, modifies, and deregisters I/O sources. |
| `Event` | Represents an individual readiness notification. |
| `Events` | A reusable collection of readiness events. |
| `Token` | A user-defined identifier associated with an I/O source. |
| `Interest` | Specifies the readiness notifications requested for a source. |
| `Source` | Interface implemented by registerable I/O sources. |
| `SourceFd` | Allows existing file descriptors to participate in polling. |
| `Waker` | Notifies a polling thread from another thread. |

## Example

A minimal TCP server that accepts incoming connections using Pollx:

```c3
import std::io;
import pollx::poll;
import pollx::event;
import pollx::events;
import pollx::net::tcp;
import pollx::token;
import pollx::interest;

fn void main() {
    LibcAllocator allocator;

    Poll poll = poll::init()!!;
    defer poll.close();

    Registry* registry = poll.registry();

    Events events = events::init(&allocator, 128);
    defer events.free(&allocator);

    TcpListener listener = tcp::bind("127.0.0.1", 8080)!!;
    defer (void)listener.close();

    Token token = { .id = 1 };

    registry.register(&listener, token, interest::READABLE)!!;
    defer (void)registry.deregister(&listener);

    io::printn("Listening on 127.0.0.1:8080");

    while (true) {
        if (catch err = poll.poll(&events, -1)) {
            if (err == io::INTERRUPTED) continue;
            unreachable("Polling failed");
        }

        for (usz i = 0; i < events.len(); i++) {
            Event ev = events.get(i)!!;

            if (ev.token().id != token.id) continue;
            if (!ev.is_readable()) continue;

            while (true) {
                TcpStream? stream = listener.accept();

                if (catch err = stream) {
                    if (err == io::WOULD_BLOCK) break;
                    if (err == io::INTERRUPTED) continue;

                    io::printfn("Accept failed: %s", err);
                    break;
                }

                io::printfn("Accepted: fd=%d", stream.fd());
                (void)stream.close();
            }
        }
    }
}
```

Additional examples are available in the [`examples/`](examples/) directory.

## Polling Model

Pollx uses readiness-based I/O. Rather than performing I/O operations
on behalf of the application, it notifies the application when a
registered source may be ready for an operation.

On Linux, Pollx uses edge-triggered epoll notifications.

Applications should continue performing non-blocking I/O operations
until the operation returns `io::WOULD_BLOCK`. Readiness notifications
do not guarantee that a subsequent operation will succeed.

A source is associated with a user-defined token when registered.
The token is returned alongside readiness notifications, allowing the
application to associate events with its own state.


## Project Status

Pollx is currently under active development and has not reached its
first stable release.

The public API may change during this period.

## Acknowledgements

Pollx draws significant inspiration from [Mio](https://github.com/tokio-rs/mio),
the low-level non-blocking I/O library for Rust.

Mio's approach to polling, readiness notifications, source registration,
tokens, and platform-specific backends influenced the architecture
and API design of Pollx.

Credit goes to Carl Lerche and the Mio contributors for their work
on the original library.

## License

Licensed under the [MIT License](LICENSE).
