module pollx::tests;

import std::io;
import std::net;
import std::net::os;
import pollx;
import pollx::event;
import pollx::net;
import pollx::unix;
import token;
import interest;
import std::os::posix;

const long TEST_TIMEOUT  = 1_000_000_000;
const long SHORT_TIMEOUT = 10_000_000;
const int MAX_RETRIES    = 16;

macro void @tracker(; @body(alloc)) {
    @pool() {
        TrackingAllocator tracker;
        tracker.init(tmem);

        defer tracker.free();

        {
            @body(&tracker);
        }

        if (tracker.has_leaks()) {
            tracker.print_report();
        }

        assert(!tracker.has_leaks());
    };
}

fn bool has_readable(event::Events* events, Token token) {
    for (usz i = 0; i < events.len(); i++) {
        event::Event ev = events.get(i)!!;

        if (ev.token().id == token.id && ev.is_readable()) {
            return true;
        }
    }

    return false;
}

fn bool has_writable(event::Events* events, Token token) {
    for (usz i = 0; i < events.len(); i++) {
        event::Event ev = events.get(i)!!;

        if (ev.token().id == token.id && ev.is_writable()) {
            return true;
        }
    }

    return false;
}

fn void assert_bytes(char[] actual, char[] expected) {
    assert(actual.len == expected.len, "Buffer length mismatch");

    foreach (i, ch : expected) {
        assert(actual[i] == ch, "Buffer contents mismatch");
    }
}

fn bool wait_readable(pollx::Poll* poll, event::Events* events, Token token) {
    for (int i = 0; i < MAX_RETRIES; i++) {
        poll.poll(events, TEST_TIMEOUT)!!;

        if (has_readable(events, token)) {
            return true;
        }
    }

    return false;
}

fn bool wait_writable(pollx::Poll* poll, event::Events* events, Token token) {
    for (int i = 0; i < MAX_RETRIES; i++) {
        poll.poll(events, TEST_TIMEOUT)!!;

        if (has_writable(events, token)) {
            return true;
        }
    }

    return false;
}

// TCP
fn net::TcpStream[2] tcp_test_pair(pollx::Poll* poll, event::Events* events) {
    pollx::Registry* registry = poll.registry();

    net::TcpListener listener = net::tcp_bind("127.0.0.1", 0)!!;
    defer (void)listener.close();

    Token listener_token = { .id = 100 };
    Token client_token   = { .id = 101 };

    registry.register(&listener, listener_token, interest::READABLE)!!;

    defer (void)registry.deregister(&listener);

    net::TcpStream client = net::tcp_connect("127.0.0.1", listener.local_port()!!)!!;

    registry.register(&client, client_token, interest::WRITABLE)!!;

    bool accepted;
    bool connected;

    net::TcpStream server;

    for (int i = 0; i < MAX_RETRIES; i++) {
        poll.poll(events, TEST_TIMEOUT)!!;

        if (!accepted && has_readable(events, listener_token)) {
            server = listener.accept()!!;
            accepted = true;
        }

        if (!connected && has_writable(events, client_token)) {
            client.check_connection()!!;
            connected = true;
        }

        if (accepted && connected) break;
    }

    assert(accepted, "TCP connection was not accepted");
    assert(connected, "TCP connection was not established");

    registry.deregister(&client)!!;

    return { client, server };
}

fn void tcp_read_exact(
    pollx::Poll* poll,
    event::Events* events,
    net::TcpStream* stream,
    Token token,
    char[] buffer
) {
    usz received;

    for (int i = 0; i < MAX_RETRIES && received < buffer.len; i++) {
        sz? result = stream.read(buffer[received:buffer.len - received]);

        if (catch err = result) {
            if (err == io::INTERRUPTED) continue;

            assert(err == io::WOULD_BLOCK);

            assert(wait_readable(poll, events, token));

            continue;
        }

        assert(result > 0, "Unexpected stream EOF");

        received += (usz)result;
    }

    assert(received == buffer.len, "Incomplete TCP read");
}

// Poll
fn void test_poll_timeout() @test {
    @tracker(; Allocator alloc) {
        pollx::Poll poll = pollx::poll_init()!!;
        defer poll.close();

        event::Events events = event::init(alloc, 128);
        defer events.free(alloc);

        assert(poll.registry() != null);
        assert(events.capacity() == 128);
        assert(events.len() == 0);

        poll.poll(&events, SHORT_TIMEOUT)!!;

        assert(events.len() == 0);

        poll.poll(&events, 0)!!;

        assert(events.len() == 0);
        assert(events.capacity() == 128);
    };
}

// Registry and selector association
fn void test_registration_lifecycle() @test {
    @tracker(; Allocator alloc) {
        pollx::Poll poll = pollx::poll_init()!!;
        defer poll.close();

        pollx::Poll other = pollx::poll_init()!!;
        defer other.close();

        pollx::Registry* registry       = poll.registry();
        pollx::Registry* other_registry = other.registry();

        event::Events events = event::init(alloc, 16);
        defer events.free(alloc);

        net::UnixStream[2] streams = net::unix_stream_pair()!!;

        defer (void)streams[0].close();
        defer (void)streams[1].close();

        Token token = { .id = 10 };

        registry.register(&streams[0], token, interest::READABLE)!!;

        // Duplicate registration must fail.

        bool duplicate_failed;

        if (catch err = registry.register(&streams[0], token, interest::READABLE)) {
            duplicate_failed = true;
        }

        assert(duplicate_failed);

        // A source cannot be associated with another selector
        // while it is already registered.

        bool association_failed;

        if (catch err = other_registry.register(&streams[0], token, interest::READABLE)) {
            association_failed = true;
        }

        assert(association_failed);

        // Modify the token and interest.

        Token modified = { .id = 20 };

        registry.reregister(&streams[0], modified, interest::WRITABLE)!!;

        poll.poll(&events, TEST_TIMEOUT)!!;

        assert(has_writable(&events, modified));
        assert(!has_writable(&events, token));

        // Deregister the source.

        registry.deregister(&streams[0])!!;

        assert(streams[1].write("hello")!! == 5);

        poll.poll(&events, SHORT_TIMEOUT)!!;

        assert(events.len() == 0);

        // A successfully deregistered source can be registered
        // with another selector.

        other_registry.register(&streams[0], token, interest::READABLE)!!;

        defer (void)other_registry.deregister(&streams[0]);

        other.poll(&events, TEST_TIMEOUT)!!;

        assert(has_readable(&events, token));

        char[16] buffer;

        sz n = streams[0].read(buffer[..])!!;

        assert_bytes(buffer[0:(usz)n], "hello");
    };
}

// TCP
fn void test_tcp_round_trip() @test {
    @tracker(; Allocator alloc) {
        pollx::Poll poll = pollx::poll_init()!!;
        defer poll.close();

        pollx::Registry* registry = poll.registry();

        event::Events events = event::init(alloc, 128);
        defer events.free(alloc);

        net::TcpStream[2] streams = tcp_test_pair(&poll, &events);

        defer (void)streams[0].close();
        defer (void)streams[1].close();

        Token client_token = { .id = 1 };
        Token server_token = { .id = 2 };

        registry.register(&streams[0], client_token, interest::READABLE)!!;

        registry.register(&streams[1], server_token, interest::READABLE)!!;

        defer (void)registry.deregister(&streams[0]);
        defer (void)registry.deregister(&streams[1]);

        // Reading an empty nonblocking stream must return
        // WOULD_BLOCK.

        char[128] buffer;

        bool would_block;

        if (catch err = streams[1].read(buffer[..])) {
            would_block = err == io::WOULD_BLOCK;
        }

        assert(would_block);

        // Client -> server.

        char[] request = "Hello from the client";

        assert(streams[0].write(request)!! == (sz)request.len);

        assert(wait_readable(&poll, &events, server_token));

        tcp_read_exact(&poll, &events, &streams[1], server_token, buffer[0:request.len]);

        assert_bytes(buffer[0:request.len], request);

        // Server -> client.

        char[] response = "Hello from the server";

        assert(streams[1].write(response)!! == (sz)response.len);

        assert(wait_readable(&poll, &events, client_token));

        tcp_read_exact(&poll, &events, &streams[0], client_token, buffer[0:response.len]);

        assert_bytes(buffer[0:response.len], response);

        // Verify independent socket descriptors.

        assert(streams[0].fd() >= 0);
        assert(streams[1].fd() >= 0);
        assert(streams[0].fd() != streams[1].fd());
    };
}

fn void test_tcp_backpressure() @test {
    @tracker(; Allocator alloc) {
        pollx::Poll poll = pollx::poll_init()!!;
        defer poll.close();

        pollx::Registry* registry = poll.registry();

        event::Events events = event::init(alloc, 128);
        defer events.free(alloc);

        net::TcpStream[2] streams = tcp_test_pair(&poll, &events);

        defer (void)streams[0].close();
        defer (void)streams[1].close();

        Token sender   = { .id = 1 };
        Token receiver = { .id = 2 };

        registry.register(&streams[0], sender, interest::WRITABLE)!!;

        registry.register(&streams[1], receiver, interest::READABLE)!!;

        defer (void)registry.deregister(&streams[0]);
        defer (void)registry.deregister(&streams[1]);

        assert(wait_writable(&poll, &events, sender));

        char[65536] buffer;

        foreach (i, &ch : buffer) {
            *ch = (char)(i % 251);
        }

        usz total_sent;
        usz total_received;
        bool blocked;

        // Exhaust the available sending capacity without
        // reading from the receiving socket.

        for (int i = 0; i < 1024; i++) {
            sz? result = streams[0].write(buffer[..]);

            if (catch err = result) {
                if (err == io::INTERRUPTED) continue;

                assert(err == io::WOULD_BLOCK);

                blocked = true;
                break;
            }

            assert(result > 0);

            total_sent += (usz)result;
        }

        assert(blocked, "Failed to trigger TCP backpressure");
        assert(total_sent > 0);

        char[65536] receive_buffer;

        // Drain all bytes accepted by the sender.

        for (int i = 0; i < 4096 && total_received < total_sent; i++) {
            sz? result = streams[1].read(receive_buffer[..]);

            if (catch err = result) {
                if (err == io::INTERRUPTED) continue;

                assert(err == io::WOULD_BLOCK);

                poll.poll(&events, TEST_TIMEOUT)!!;

                continue;
            }

            assert(result > 0);

            total_received += (usz)result;
        }

        assert(total_received == total_sent);

        // Query the socket's current writable readiness.

        registry.reregister(&streams[0], sender, interest::WRITABLE)!!;

        assert(wait_writable(&poll, &events, sender));

        // The sender must be able to make progress again.

        assert(streams[0].write("done")!! == 4);
    };
}

fn sz udp_recv_wait(
    pollx::Poll* poll,
    event::Events* events,
    net::UdpSocket* socket,
    Token token,
    char[] buffer,
    net::DatagramAddress* sender
) {
    for (int i = 0; i < MAX_RETRIES; i++) {
        sz? result = socket.recv_from(buffer, sender);

        if (catch err = result) {
            if (err == io::INTERRUPTED) continue;

            assert(err == io::WOULD_BLOCK);
            assert(wait_readable(poll, events, token));

            continue;
        }

        return result;
    }

    unreachable("UDP receive retry limit exceeded");
}

// UDP
fn void test_udp_round_trip() @test {
    @tracker(; Allocator alloc) {
        pollx::Poll poll = pollx::poll_init()!!;
        defer poll.close();

        pollx::Registry* registry = poll.registry();

        event::Events events = event::init(alloc, 128);
        defer events.free(alloc);

        net::UdpSocket server = net::udp_bind("127.0.0.1", 0)!!;
        defer (void)server.close();

        net::UdpSocket client = net::udp_bind("127.0.0.1", 0)!!;
        defer (void)client.close();

        Token server_token = { .id = 1 };
        Token client_token = { .id = 2 };

        registry.register(&server, server_token, interest::READABLE)!!;
        registry.register(&client, client_token, interest::READABLE)!!;

        defer (void)registry.deregister(&server);
        defer (void)registry.deregister(&client);

        AddrInfo* ai = net::addrinfo(
            "127.0.0.1",
            server.local_port()!!,
            os::AF_INET,
            os::SOCK_DGRAM
        )!!;

        defer os::freeaddrinfo(ai);

        client.connect(ai)!!;

        char[128] buffer;
        net::DatagramAddress sender;

        // Empty socket must return WOULD_BLOCK.
        bool would_block;

        if (catch err = server.recv_from(buffer[..], &sender)) {
            would_block = err == io::WOULD_BLOCK;
        }

        assert(would_block);

        // Verify message boundaries.
        assert(client.send("first")!! == 5);
        assert(client.send("second")!! == 6);

        assert(wait_readable(&poll, &events, server_token));

        sz n = udp_recv_wait(&poll, &events, &server, server_token, buffer[..], &sender);

        assert_bytes(buffer[0:(usz)n], "first");

        n = udp_recv_wait(&poll, &events, &server, server_token, buffer[..], &sender);

        assert_bytes(buffer[0:(usz)n], "second");

        // Verify zero-length datagram transmission.
        assert(client.send(buffer[0:0])!! == 0);

        n = udp_recv_wait(&poll, &events, &server, server_token, buffer[..], &sender);

        assert(n == 0);
        assert(sender.len > 0);

        // Verify that the receive queue is drained.
        would_block = false;

        net::DatagramAddress unused;

        if (catch err = server.recv_from(buffer[..], &unused)) {
            would_block = err == io::WOULD_BLOCK;
        }

        assert(would_block);

        // Reply using the captured sender address.
        assert(server.send_to("reply", &sender)!! == 5);

        assert(wait_readable(&poll, &events, client_token));

        n = udp_recv_wait(&poll, &events, &client, client_token, buffer[..], &unused);

        assert_bytes(buffer[0:(usz)n], "reply");

        // Verify repeated readiness after draining the queue.
        assert(client.send("again")!! == 5);

        assert(wait_readable(&poll, &events, server_token));

        n = udp_recv_wait(&poll, &events, &server, server_token, buffer[..], &sender);

        assert_bytes(buffer[0:(usz)n], "again");
    };
}

// Unix domain sockets
fn void test_unix_stream() @test {
    @tracker(; Allocator alloc) {
        pollx::Poll poll = pollx::poll_init()!!;
        defer poll.close();

        pollx::Registry* registry = poll.registry();

        event::Events events = event::init(alloc, 128);
        defer events.free(alloc);

        // Reject empty filesystem paths.

        bool invalid;

        if (catch err = net::unix_address("")) {
            invalid = true;
        }

        assert(invalid);

        // Reject paths exceeding sockaddr_un's capacity.

        char[109] long_path;

        foreach (&ch : long_path) {
            *ch = 'a';
        }

        invalid = false;

        if (catch err = net::unix_address((String)long_path[..])) {
            invalid = true;
        }

        assert(invalid);

        // Reject embedded null bytes in filesystem paths.

        invalid = false;

        if (catch err = net::unix_address("pollx\0test")) {
            invalid = true;
        }

        assert(invalid);

        // Abstract addresses require no filesystem cleanup.

        net::UnixAddress address = net::unix_abstract_address("pollx-test-stream")!!;

        net::UnixListener listener = net::unix_listen_at(address)!!;
        defer (void)listener.close();

        Token listener_token = { .id = 1 };
        Token server_token   = { .id = 2 };
        Token client_token   = { .id = 3 };

        registry.register(&listener, listener_token, interest::READABLE)!!;

        defer (void)registry.deregister(&listener);

        // Accepting without a pending connection must return
        // WOULD_BLOCK.

        bool would_block;

        if (catch err = listener.accept()) {
            would_block = err == io::WOULD_BLOCK;
        }

        assert(would_block);

        net::UnixStream client = net::unix_stream_connect_at(address)!!;

        defer (void)client.close();

        assert(wait_readable(&poll, &events, listener_token));

        net::UnixStream server = listener.accept()!!;
        defer (void)server.close();

        registry.register(&server, server_token, interest::READABLE)!!;

        defer (void)registry.deregister(&server);

        assert(client.write("unix stream")!! == 11);

        assert(wait_readable(&poll, &events, server_token));

        char[128] buffer;

        sz n = server.read(buffer[..])!!;

        assert_bytes(buffer[0:(usz)n], "unix stream");

        // Receive queue should now be empty.

        would_block = false;

        if (catch err = server.read(buffer[..])) {
            would_block = err == io::WOULD_BLOCK;
        }

        assert(would_block);

        // Write before registering the receiving socket.

        assert(server.write("response")!! == 8);

        registry.register(&client, client_token, interest::READABLE)!!;

        defer (void)registry.deregister(&client);

        // Registering an already-readable socket must still
        // produce a readiness notification.

        assert(wait_readable(&poll, &events, client_token));

        n = client.read(buffer[..])!!;

        assert_bytes(buffer[0:(usz)n], "response");
    };
}

fn void test_unix_socket_pairs() @test {
    @tracker(; Allocator alloc) {
        pollx::Poll poll = pollx::poll_init()!!;
        defer poll.close();

        pollx::Registry* registry = poll.registry();

        event::Events events = event::init(alloc, 128);
        defer events.free(alloc);

        net::UnixStream[2] streams = net::unix_stream_pair()!!;

        defer (void)streams[0].close();
        defer if (streams[1].fd() >= 0) {
            (void)streams[1].close();
        }

        net::UnixDatagram[2] datagrams = net::unix_datagram_pair()!!;

        defer (void)datagrams[0].close();
        defer (void)datagrams[1].close();

        Token stream_token   = { .id = 1 };
        Token datagram_token = { .id = 2 };

        registry.register(&streams[0], stream_token, interest::READABLE)!!;

        registry.register(&datagrams[0], datagram_token, interest::READABLE)!!;

        defer (void)registry.deregister(&streams[0]);
        defer (void)registry.deregister(&datagrams[0]);

        // Different source types sharing the same selector.

        assert(streams[1].write("stream")!! == 6);

        assert(datagrams[1].send("one")!! == 3);
        assert(datagrams[1].send("two")!! == 3);

        bool stream_ready;
        bool datagram_ready;

        for (int i = 0; i < MAX_RETRIES; i++) {
            poll.poll(&events, TEST_TIMEOUT)!!;

            stream_ready |= has_readable(&events, stream_token);
            datagram_ready |= has_readable(&events, datagram_token);

            if (stream_ready && datagram_ready) break;
        }

        assert(stream_ready);
        assert(datagram_ready);

        char[128] buffer;

        sz n = streams[0].read(buffer[..])!!;

        assert_bytes(buffer[0:(usz)n], "stream");

        // Datagram boundaries.

        n = datagrams[0].recv(buffer[..])!!;

        assert_bytes(buffer[0:(usz)n], "one");

        n = datagrams[0].recv(buffer[..])!!;

        assert_bytes(buffer[0:(usz)n], "two");

        // Bidirectional stream communication.

        assert(streams[0].write("back")!! == 4);

        n = streams[1].read(buffer[..])!!;

        assert_bytes(buffer[0:(usz)n], "back");

        // Bidirectional datagram communication.

        assert(datagrams[0].send("back")!! == 4);

        n = datagrams[1].recv(buffer[..])!!;

        assert_bytes(buffer[0:(usz)n], "back");

        // Closing the stream peer must produce EOF.

        streams[1].close()!!;

        assert(wait_readable(&poll, &events, stream_token));

        n = streams[0].read(buffer[..])!!;

        assert(n == 0, "Expected stream EOF");
    };
}

// Waker
fn void test_waker() @test {
    @tracker(; Allocator alloc) {
        pollx::Poll poll = pollx::poll_init()!!;
        defer poll.close();

        pollx::Registry* registry = poll.registry();

        event::Events events = event::init(alloc, 128);
        defer events.free(alloc);

        Token token = { .id = 42 };

        pollx::Waker waker = pollx::init(registry, token)!!;
        defer (void)waker.close();

        // No wakeup requested.

        poll.poll(&events, SHORT_TIMEOUT)!!;

        assert(events.len() == 0);

        // Single wakeup.

        waker.wake()!!;

        poll.poll(&events, TEST_TIMEOUT)!!;

        assert(events.len() == 1);
        assert(has_readable(&events, token));

        // No repeated stale notification.

        poll.poll(&events, SHORT_TIMEOUT)!!;

        assert(events.len() == 0);

        // Repeated independent wakeups.

        for (int i = 0; i < 10; i++) {
            waker.wake()!!;

            poll.poll(&events, TEST_TIMEOUT)!!;

            assert(events.len() == 1);
            assert(has_readable(&events, token));
        }

        // Multiple wakeups before polling may be coalesced.

        for (int i = 0; i < 100; i++) {
            waker.wake()!!;
        }

        poll.poll(&events, TEST_TIMEOUT)!!;

        assert(events.len() == 1);
        assert(has_readable(&events, token));

        // Coalesced notifications must not produce an endless
        // sequence of stale events.

        poll.poll(&events, SHORT_TIMEOUT)!!;

        assert(events.len() == 0);

        // Subsequent wakeups must still work.

        waker.wake()!!;

        poll.poll(&events, TEST_TIMEOUT)!!;

        assert(has_readable(&events, token));
    };
}

// SourceFd
fn void test_sourcefd() @test {
    @tracker(; Allocator alloc) {
        pollx::Poll poll = pollx::poll_init()!!;
        defer poll.close();

        pollx::Registry* registry = poll.registry();

        event::Events events = event::init(alloc, 128);
        defer events.free(alloc);

        net::UnixStream[2] streams = net::unix_stream_pair()!!;

        defer (void)streams[0].close();
        defer (void)streams[1].close();

        // SourceFd borrows the descriptor. Ownership remains
        // with UnixStream.

        unix::SourceFd source = {
            .fd = streams[0].fd(),
        };

        Token token = { .id = 42 };

        registry.register(&source, token, interest::READABLE)!!;

        assert(streams[1].write("sourcefd")!! == 8);

        assert(wait_readable(&poll, &events, token));

        char[128] buffer;

        sz n = streams[0].read(buffer[..])!!;

        assert_bytes(buffer[0:(usz)n], "sourcefd");

        // Modify the borrowed descriptor's registration.

        Token modified = { .id = 43 };

        registry.reregister(&source, modified, interest::WRITABLE)!!;

        poll.poll(&events, TEST_TIMEOUT)!!;

        assert(has_writable(&events, modified));
        assert(!has_writable(&events, token));

        registry.deregister(&source)!!;

        // Deregistration must not close the borrowed FD.

        assert(streams[1].write("still alive")!! == 11);

        poll.poll(&events, SHORT_TIMEOUT)!!;

        assert(events.len() == 0);

        n = streams[0].read(buffer[..])!!;

        assert_bytes(buffer[0:(usz)n], "still alive");

        // The owning socket should subsequently be able
        // to register itself.

        registry.register(&streams[0], token, interest::READABLE)!!;

        defer (void)registry.deregister(&streams[0]);

        assert(streams[1].write("registered again")!! == 16);

        assert(wait_readable(&poll, &events, token));

        n = streams[0].read(buffer[..])!!;

        assert_bytes(buffer[0:(usz)n], "registered again");
    };
}

fn void test_socket_close_idempotency() @test {
    net::TcpListener listener = net::tcp_bind("127.0.0.1", 0)!!;

    assert(listener.fd() >= 0);
    listener.close()!!;
    assert(listener.fd() == -1);
    listener.close()!!;

    net::UdpSocket udp = net::udp_bind("127.0.0.1", 0)!!;

    assert(udp.fd() >= 0);
    udp.close()!!;
    assert(udp.fd() == -1);
    udp.close()!!;

    net::UnixStream[2] streams = net::unix_stream_pair()!!;

    foreach (&stream : streams) {
        assert(stream.fd() >= 0);
        stream.close()!!;
        assert(stream.fd() == -1);
        stream.close()!!;
    }

    net::UnixDatagram[2] datagrams = net::unix_datagram_pair()!!;

    foreach (&datagram : datagrams) {
        assert(datagram.fd() >= 0);
        datagram.close()!!;
        assert(datagram.fd() == -1);
        datagram.close()!!;
    }

    net::UnixAddress address = net::unix_abstract_address("pollx-test-close")!!;

    net::UnixListener unix_listener = net::unix_listen_at(address)!!;

    assert(unix_listener.fd() >= 0);
    unix_listener.close()!!;
    assert(unix_listener.fd() == -1);
    unix_listener.close()!!;
}

fn void test_tcp_stream_close() @test {
    @tracker(; Allocator alloc) {
        pollx::Poll poll = pollx::poll_init()!!;
        defer poll.close();

        event::Events events = event::init(alloc, 16);
        defer events.free(alloc);

        net::TcpStream[2] streams = tcp_test_pair(&poll, &events);

        foreach (&stream : streams) {
            assert(stream.fd() >= 0);

            stream.close()!!;
            assert(stream.fd() == -1);

            stream.close()!!;
            assert(stream.fd() == -1);
        }
    };
}

const int FAILURE_ITERATIONS = 128;

fn usz count_open_fds() {
    DIRPtr dir = posix::opendir("/proc/self/fd");

    defer if (dir) posix::closedir(dir);

    usz count;

    while (posix::readdir(dir) != null) {
        count++;
    }

    return count;
}

fn void test_fd_lifecycle_leaks() @test {
    usz before = count_open_fds();

    for (int i = 0; i < FAILURE_ITERATIONS; i++) {
        pollx::Poll poll = pollx::poll_init()!!;
        defer poll.close();

        Token token = { .id = 42 };

        pollx::Waker waker = pollx::init(poll.registry(), token)!!;

        defer (void)waker.close();

        net::TcpListener listener = net::tcp_bind("127.0.0.1", 0)!!;

        defer (void)listener.close();

        net::UdpSocket udp = net::udp_bind("127.0.0.1", 0)!!;

        defer (void)udp.close();

        net::UnixStream[2] streams = net::unix_stream_pair()!!;

        defer (void)streams[0].close();
        defer (void)streams[1].close();

        net::UnixDatagram[2] datagrams = net::unix_datagram_pair()!!;

        defer (void)datagrams[0].close();
        defer (void)datagrams[1].close();
    }

    usz after = count_open_fds();

    assert(before == after, "File descriptor leak detected");
}

fn void test_tcp_bind_failure_cleanup() @test {
    net::TcpListener listener = net::tcp_bind("127.0.0.1", 0)!!;

    defer (void)listener.close();

    ushort port = listener.local_port()!!;

    usz before = count_open_fds();

    for (int i = 0; i < FAILURE_ITERATIONS; i++) {
        net::TcpListener? duplicate = net::tcp_bind("127.0.0.1", port);

        if (catch err = duplicate) {
            continue;
        }

        (void)duplicate.close();

        assert(false, "Duplicate TCP bind succeeded");
    }

    assert(count_open_fds() == before, "Failed TCP bind leaked descriptors");

    // The original listener must remain operational.
    assert(listener.local_port()!! == port);
}

fn void test_udp_bind_failure_cleanup() @test {
    net::UdpSocket socket = net::udp_bind("127.0.0.1", 0)!!;

    defer (void)socket.close();

    ushort port = socket.local_port()!!;

    usz before = count_open_fds();

    for (int i = 0; i < FAILURE_ITERATIONS; i++) {
        net::UdpSocket? duplicate = net::udp_bind("127.0.0.1", port);

        if (catch err = duplicate) {
            continue;
        }

        (void)duplicate.close();

        assert(false, "Duplicate UDP bind succeeded");
    }

    assert(count_open_fds() == before, "Failed UDP bind leaked descriptors");

    assert(socket.local_port()!! == port);
}

fn void test_unix_bind_failure_cleanup() @test {
    net::UnixAddress address = net::unix_abstract_address("pollx-test-bind-failure")!!;

    net::UnixListener listener = net::unix_listen_at(address)!!;

    defer (void)listener.close();

    usz before = count_open_fds();

    for (int i = 0; i < FAILURE_ITERATIONS; i++) {
        net::UnixListener? duplicate = net::unix_listen_at(address);

        if (catch err = duplicate) {
            continue;
        }

        (void)duplicate.close();

        assert(false, "Duplicate Unix bind succeeded");
    }

    assert(count_open_fds() == before, "Failed Unix bind leaked descriptors");
}

fn void test_unix_datagram_bind_failure_cleanup() @test {
    net::UnixAddress address = net::unix_abstract_address("pollx-test-dgram-bind-failure")!!;

    net::UnixDatagram socket = net::unix_datagram_bind_at(address)!!;

    defer (void)socket.close();

    usz before = count_open_fds();

    for (int i = 0; i < FAILURE_ITERATIONS; i++) {
        net::UnixDatagram? duplicate = net::unix_datagram_bind_at(address);

        if (catch err = duplicate) {
            continue;
        }

        (void)duplicate.close();

        assert(false, "Duplicate Unix datagram bind succeeded");
    }

    assert(count_open_fds() == before, "Failed Unix datagram bind leaked descriptors");
}

fn void test_unix_connect_failure_cleanup() @test {
    net::UnixAddress address = net::unix_abstract_address("pollx-test-nonexistent-listener")!!;

    usz before = count_open_fds();

    for (int i = 0; i < FAILURE_ITERATIONS; i++) {
        net::UnixStream? stream = net::unix_stream_connect_at(address);

        if (catch err = stream) {
            continue;
        }

        (void)stream.close();

        assert(false, "Unexpected Unix connection success");
    }

    assert(count_open_fds() == before, "Failed Unix connect leaked descriptors");
}

fn void test_tcp_connection_refused() @test {
    @tracker(; Allocator alloc) {
        usz before = count_open_fds();

        {
            pollx::Poll poll = pollx::poll_init()!!;
            defer poll.close();

            pollx::Registry* registry = poll.registry();

            event::Events events = event::init(alloc, 16);
            defer events.free(alloc);

            // Reserve a local TCP port, then release it.

            net::TcpListener listener = net::tcp_bind("127.0.0.1", 0)!!;

            ushort port = listener.local_port()!!;

            listener.close()!!;

            net::TcpStream? pending = net::tcp_connect("127.0.0.1", port);

            if (catch err = pending) {
                // Immediate connection failure is also possible.
                // No descriptor should escape the constructor.
            } else {
                net::TcpStream stream = pending;

                defer (void)stream.close();

                Token token = { .id = 1 };

                registry.register(&stream, token, interest::WRITABLE)!!;

                defer (void)registry.deregister(&stream);

                assert(wait_writable(&poll, &events, token));

                bool connection_failed;

                if (catch e = stream.check_connection()) {
                    connection_failed = true;
                }

                assert(connection_failed, "Expected TCP connection failure");

                assert(stream.fd() >= 0);
            }
        }

        assert(count_open_fds() == before, "Failed TCP connection leaked descriptors");
    };
}

fn void test_registration_failure_state() @test {
    @tracker(; Allocator alloc) {
        pollx::Poll poll = pollx::poll_init()!!;
        defer poll.close();

        pollx::Poll other = pollx::poll_init()!!;
        defer other.close();

        pollx::Registry* registry       = poll.registry();
        pollx::Registry* other_registry = other.registry();

        event::Events events = event::init(alloc, 16);
        defer events.free(alloc);

        net::UnixStream[2] streams = net::unix_stream_pair()!!;

        defer (void)streams[0].close();
        defer (void)streams[1].close();

        Token token = { .id = 10 };
        Token wrong = { .id = 20 };

        bool failed;

        // Reregistering an unregistered source must fail.

        if (catch err = registry.reregister(&streams[0], token, interest::READABLE)) {
            failed = true;
        }

        assert(failed);

        // Deregistering an unregistered source must fail.

        failed = false;

        if (catch err = registry.deregister(&streams[0])) {
            failed = true;
        }

        assert(failed);

        // Failed operations must not prevent registration.

        registry.register(&streams[0], token, interest::READABLE)!!;

        // Attempt to modify through an unrelated selector.

        failed = false;

        if (catch err = other_registry.reregister(&streams[0], wrong, interest::WRITABLE)) {
            failed = true;
        }

        assert(failed);

        // Attempt to deregister through an unrelated selector.

        failed = false;

        if (catch err = other_registry.deregister(&streams[0])) {
            failed = true;
        }

        assert(failed);

        // Original registration must still be intact.

        assert(streams[1].write("alive")!! == 5);

        assert(wait_readable(&poll, &events, token));

        char[16] buffer;

        sz n = streams[0].read(buffer[..])!!;

        assert_bytes(buffer[0:(usz)n], "alive");

        // Original selector must still own the association.

        registry.deregister(&streams[0])!!;

        // A different selector can now register the source.

        other_registry.register(&streams[0], wrong, interest::READABLE)!!;

        defer (void)other_registry.deregister(&streams[0]);

        assert(streams[1].write("again")!! == 5);

        assert(wait_readable(&other, &events, wrong));
    };
}

fn void test_invalid_sourcefd_registration() @test {
    @tracker(; Allocator alloc) {
        pollx::Poll poll = pollx::poll_init()!!;
        defer poll.close();

        pollx::Registry* registry = poll.registry();

        unix::SourceFd source = {
            .fd = -1,
        };

        Token token = { .id = 1 };

        usz before = count_open_fds();

        for (int i = 0; i < FAILURE_ITERATIONS; i++) {
            bool failed;

            if (catch err = registry.register(&source, token, interest::READABLE)) {
                failed = true;
            }

            assert(failed);
        }

        assert(count_open_fds() == before);
    };
}

const int CAPACITY_TEST_SOURCES = 16;

fn void test_events_capacity_overflow() @test {
    @tracker(; Allocator alloc) {
        pollx::Poll poll = pollx::poll_init()!!;
        defer poll.close();

        pollx::Registry* registry = poll.registry();

        event::Events events = event::init(alloc, 4);
        defer events.free(alloc);

        net::UnixDatagram[2][CAPACITY_TEST_SOURCES] pairs;

        bool[CAPACITY_TEST_SOURCES] seen;

        int created;

        defer {
            for (int i = 0; i < created; i++) {
                (void)pairs[i][0].close();
                (void)pairs[i][1].close();
            }
        }

        for (int i = 0; i < CAPACITY_TEST_SOURCES; i++) {
            pairs[i] = net::unix_datagram_pair()!!;
            created++;

            Token token = { .id = (ulong)i + 1 };

            registry.register(&pairs[i][0], token, interest::READABLE)!!;

            assert(pairs[i][1].send("x")!! == 1);
        }

        int received;

        char[8] buffer;

        for (int attempt = 0; attempt < MAX_RETRIES
            && received < CAPACITY_TEST_SOURCES; attempt++) {
            poll.poll(&events, TEST_TIMEOUT)!!;

            assert(events.len() <= events.capacity());
            assert(events.capacity() == 4);

            for (usz j = 0; j < events.len(); j++) {
                event::Event ev = events.get(j)!!;

                if (!ev.is_readable()) continue;

                int index = (int)ev.token().id - 1;

                assert(index >= 0);
                assert(index < CAPACITY_TEST_SOURCES);

                if (seen[index]) continue;

                sz n = pairs[index][0].recv(buffer[..])!!;

                assert_bytes(buffer[0:(usz)n], "x");

                seen[index] = true;
                received++;
            }
        }

        assert(received == CAPACITY_TEST_SOURCES, "Readiness events were lost");

        foreach (value : seen) {
            assert(value);
        }

        // All queues have been drained.

        poll.poll(&events, SHORT_TIMEOUT)!!;

        assert(events.len() == 0);
    };
}

fn void test_unix_addressed_datagrams() @test {
    @tracker(; Allocator alloc) {
        pollx::Poll poll = pollx::poll_init()!!;
        defer poll.close();

        pollx::Registry* registry = poll.registry();

        event::Events events = event::init(alloc, 16);
        defer events.free(alloc);

        net::UnixAddress server_address = net::unix_abstract_address("pollx-test-dgram-server")!!;

        net::UnixAddress client_address = net::unix_abstract_address("pollx-test-dgram-client")!!;

        net::UnixDatagram server = net::unix_datagram_bind_at(server_address)!!;

        defer (void)server.close();

        net::UnixDatagram client = net::unix_datagram_bind_at(client_address)!!;

        defer (void)client.close();

        Token server_token = { .id = 1 };
        Token client_token = { .id = 2 };

        registry.register(&server, server_token, interest::READABLE)!!;

        registry.register(&client, client_token, interest::READABLE)!!;

        defer (void)registry.deregister(&server);
        defer (void)registry.deregister(&client);

        // Send without connecting either socket.

        assert(client.send_to("request", &server_address)!! == 7);

        assert(wait_readable(&poll, &events, server_token));

        char[128] buffer;
        net::UnixAddress sender;

        sz n = server.recv_from(buffer[..], &sender)!!;

        assert_bytes(buffer[0:(usz)n], "request");

        // Reply using the address returned by recv_from().

        assert(server.send_to("reply", &sender)!! == 5);

        assert(wait_readable(&poll, &events, client_token));

        n = client.recv_from(buffer[..], &sender)!!;

        assert_bytes(buffer[0:(usz)n], "reply");

        // Test a second independent readiness cycle.

        assert(client.send_to("again", &server_address)!! == 5);

        assert(wait_readable(&poll, &events, server_token));

        n = server.recv_from(buffer[..], &sender)!!;

        assert_bytes(buffer[0:(usz)n], "again");
    };
}

fn void test_udp_peek() @test {
    @tracker(; Allocator alloc) {
        pollx::Poll poll = pollx::poll_init()!!;
        defer poll.close();

        pollx::Registry* registry = poll.registry();

        event::Events events = event::init(alloc, 16);
        defer events.free(alloc);

        net::UdpSocket server = net::udp_bind("127.0.0.1", 0)!!;

        defer (void)server.close();

        net::UdpSocket client = net::udp_bind("127.0.0.1", 0)!!;

        defer (void)client.close();

        AddrInfo* ai = net::addrinfo(
            "127.0.0.1",
            server.local_port()!!,
            os::AF_INET,
            os::SOCK_DGRAM
        )!!;

        defer os::freeaddrinfo(ai);

        client.connect(ai)!!;

        Token token = { .id = 1 };

        registry.register(&server, token, interest::READABLE)!!;

        defer (void)registry.deregister(&server);

        char[128] buffer;
        net::DatagramAddress sender;

        bool would_block;

        // Peeking into an empty socket must return WOULD_BLOCK.

        if (catch err = server.peek(buffer[..])) {
            would_block = err == io::WOULD_BLOCK;
        }

        assert(would_block);

        // Send the first datagram.

        assert(client.send("first")!! == 5);

        assert(wait_readable(&poll, &events, token));

        // Peeking must not consume the datagram.

        sz n = server.peek(buffer[..])!!;

        assert_bytes(buffer[0:(usz)n], "first");

        // Peek with sender address retrieval.

        n = server.peek_from(buffer[..], &sender)!!;

        assert_bytes(buffer[0:(usz)n], "first");
        assert(sender.len > 0);

        // Repeated peeking must return the same datagram.

        n = server.peek(buffer[..])!!;

        assert_bytes(buffer[0:(usz)n], "first");

        // Actually consume the first datagram.

        n = server.recv(buffer[..])!!;

        assert_bytes(buffer[0:(usz)n], "first");

        // Verify that the receive queue is now empty.

        would_block = false;

        if (catch err = server.peek(buffer[..])) {
            would_block = err == io::WOULD_BLOCK;
        }

        assert(would_block);

        // Send the second datagram independently.

        assert(client.send("second")!! == 6);

        // A new datagram must produce another readiness event
        // after the receive queue was drained.

        assert(wait_readable(&poll, &events, token));

        // Peeking must not consume the second datagram either.

        n = server.peek(buffer[..])!!;

        assert_bytes(buffer[0:(usz)n], "second");

        n = server.peek_from(buffer[..], &sender)!!;

        assert_bytes(buffer[0:(usz)n], "second");
        assert(sender.len > 0);

        // Consume the second datagram.

        n = server.recv(buffer[..])!!;

        assert_bytes(buffer[0:(usz)n], "second");

        // Both peek variants must return WOULD_BLOCK
        // when the receive queue is empty.

        would_block = false;

        if (catch err = server.peek(buffer[..])) {
            would_block = err == io::WOULD_BLOCK;
        }

        assert(would_block);

        would_block = false;

        if (catch err = server.peek_from(buffer[..], &sender)) {
            would_block = err == io::WOULD_BLOCK;
        }

        assert(would_block);

        // No stale readiness notifications should remain.

        poll.poll(&events, SHORT_TIMEOUT)!!;

        assert(events.len() == 0);
    };
}

fn void test_close_registered_source() @test {
    @tracker(; Allocator alloc) {
        pollx::Poll poll = pollx::poll_init()!!;
        defer poll.close();

        pollx::Registry* registry = poll.registry();

        event::Events events = event::init(alloc, 16);
        defer events.free(alloc);

        net::UnixStream[2] streams = net::unix_stream_pair()!!;

        defer (void)streams[1].close();

        Token old_token = { .id = 1 };
        Token new_token = { .id = 2 };

        registry.register(&streams[0], old_token, interest::READABLE)!!;

        int old_fd = streams[0].fd();

        streams[0].close()!!;

        assert(streams[0].fd() == -1);

        net::UnixStream[2] replacement = net::unix_stream_pair()!!;

        defer (void)replacement[0].close();
        defer (void)replacement[1].close();

        assert(replacement[0].fd() == old_fd);

        registry.register(&replacement[0], new_token, interest::READABLE)!!;

        defer (void)registry.deregister(&replacement[0]);

        // Closing the old source again must not affect
        // the replacement socket or its registration.

        streams[0].close()!!;

        assert(replacement[1].write("new")!! == 3);

        poll.poll(&events, TEST_TIMEOUT)!!;

        assert(has_readable(&events, new_token));
        assert(!has_readable(&events, old_token));

        char[16] buffer;

        sz n = replacement[0].read(buffer[..])!!;

        assert_bytes(buffer[0:(usz)n], "new");
    };
}
