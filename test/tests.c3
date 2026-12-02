module pollx::tests;

import std::io;
import std::net;
import std::net::os;
import std::os::posix;
import pollx::poll;
import pollx::event;
import pollx::events;
import pollx::waker;
import pollx::net;
import pollx::unix;
import pollx::token;
import pollx::interest;
import pollx::sys::raw_event @public;
import pollx::sys::unix_socket @public;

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

fn bool has_readable(events::Events* events, Token token) {
    for (usz i = 0; i < events.len(); i++) {
        event::Event ev = events.get(i)!!;

        if (ev.token().id == token.id && ev.is_readable()) {
            return true;
        }
    }

    return false;
}

fn bool has_writable(events::Events* events, Token token) {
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

fn bool wait_readable(poll::Poll* poll, events::Events* events, Token token) {
    for (int i = 0; i < MAX_RETRIES; i++) {
        poll.poll(events, TEST_TIMEOUT)!!;

        if (has_readable(events, token)) {
            return true;
        }
    }

    return false;
}

fn bool wait_writable(poll::Poll* poll, events::Events* events, Token token) {
    for (int i = 0; i < MAX_RETRIES; i++) {
        poll.poll(events, TEST_TIMEOUT)!!;

        if (has_writable(events, token)) {
            return true;
        }
    }

    return false;
}

// TCP
fn tcp::TcpStream[2] tcp_test_pair(poll::Poll* poll, events::Events* events) {
    poll::Registry* registry = poll.registry();

    tcp::TcpListener listener = tcp::bind("127.0.0.1", 0)!!;
    assert_fd_flags(listener.fd());
    defer (void)listener.close();

    Token listener_token = { .id = 100 };
    Token client_token   = { .id = 101 };

    registry.register(&listener, listener_token, interest::READABLE)!!;

    defer (void)registry.deregister(&listener);

    tcp::TcpStream client = pollx::net::tcp::connect("127.0.0.1", listener.local_port()!!)!!;
    assert_fd_flags(client.fd());

    registry.register(&client, client_token, interest::WRITABLE)!!;

    bool accepted;
    bool connected;

    tcp::TcpStream server;

    for (int i = 0; i < MAX_RETRIES; i++) {
        poll.poll(events, TEST_TIMEOUT)!!;

        if (!accepted && has_readable(events, listener_token)) {
            server = listener.accept()!!;
            assert_fd_flags(server.fd());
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
    poll::Poll* poll,
    events::Events* events,
    tcp::TcpStream* stream,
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

// Registry and selector association
fn void test_registration_lifecycle() @test {
    @tracker(; Allocator alloc) {
        poll::Poll poll = poll::init()!!;
        defer poll.close();

        poll::Poll other = poll::init()!!;
        defer other.close();

        poll::Registry* registry       = poll.registry();
        poll::Registry* other_registry = other.registry();

        events::Events events = events::init(alloc, 16);
        defer events.free(alloc);

        unix_stream::UnixStream[2] streams = unix_stream::pair()!!;

        defer (void)streams[0].close();
        defer (void)streams[1].close();

        Token token = { .id = 10 };

        Token wrong = { .id = 30 };

        bool failed;

        // Reregistering an unregistered source must fail.

        if (catch registry.reregister(&streams[0], token, interest::READABLE)) {
            failed = true;
        }

        assert(failed);

        // Deregistering an unregistered source must fail.

        failed = false;

        if (catch registry.deregister(&streams[0])) {
            failed = true;
        }

        assert(failed);

        registry.register(&streams[0], token, interest::READABLE)!!;

        // Duplicate registration must fail.

        bool duplicate_failed;

        if (catch registry.register(&streams[0], token, interest::READABLE)) {
            duplicate_failed = true;
        }

        assert(duplicate_failed);

        // A source cannot be associated with another selector
        // while it is already registered.

        bool association_failed;

        if (catch other_registry.register(&streams[0], token, interest::READABLE)) {
            association_failed = true;
        }

        assert(association_failed);

        // Attempt to modify through an unrelated selector.

        failed = false;

        if (catch other_registry.reregister(&streams[0], wrong, interest::WRITABLE)) {
            failed = true;
        }

        assert(failed);

        // Attempt to deregister through an unrelated selector.

        failed = false;

        if (catch other_registry.deregister(&streams[0])) {
            failed = true;
        }

        assert(failed);

        // Original registration must still be intact.

        assert(streams[1].write("alive")!! == 5);

        assert(wait_readable(&poll, &events, token));

        char[16] failure_buffer;

        sz failure_n = streams[0].read(failure_buffer[..])!!;

        assert_bytes(failure_buffer[0:(usz)failure_n], "alive");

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
        poll::Poll poll = poll::init()!!;
        defer poll.close();

        poll::Registry* registry = poll.registry();

        events::Events events = events::init(alloc, 128);
        defer events.free(alloc);

        tcp::TcpStream[2] streams = tcp_test_pair(&poll, &events);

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
        poll::Poll poll = poll::init()!!;
        defer poll.close();

        poll::Registry* registry = poll.registry();

        events::Events events = events::init(alloc, 128);
        defer events.free(alloc);

        tcp::TcpStream[2] streams = tcp_test_pair(&poll, &events);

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

        bool writable_again;

        // Drain all bytes accepted by the sender.

        for (int i = 0; i < 4096 && total_received < total_sent; i++) {
            sz? result = streams[1].read(receive_buffer[..]);

            if (catch err = result) {
                if (err == io::INTERRUPTED) continue;

                assert(err == io::WOULD_BLOCK);

                poll.poll(&events, TEST_TIMEOUT)!!;
                writable_again |= has_writable(&events, sender);

                continue;
            }

            assert(result > 0);

            total_received += (usz)result;
        }

        assert(total_received == total_sent);

        if (!writable_again) {
            writable_again = wait_writable(&poll, &events, sender);
        }
        assert(writable_again, "Natural writable readiness was not restored");

        // The sender must be able to make progress again.

        assert(streams[0].write("done")!! == 4);
    };
}

fn sz udp_recv_wait(
    poll::Poll* poll,
    events::Events* events,
    pollx::net::udp::UdpSocket* socket,
    Token token,
    char[] buffer,
    udp::DatagramAddress* sender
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
fn void check_udp_round_trip(String host, AIFamily family, Socklen_t address_len) {
    @tracker(; Allocator alloc) {
        poll::Poll poll = poll::init()!!;
        defer poll.close();

        poll::Registry* registry = poll.registry();

        events::Events events = events::init(alloc, 128);
        defer events.free(alloc);

        pollx::net::udp::UdpSocket server = udp::bind(host, 0)!!;
        defer (void)server.close();

        pollx::net::udp::UdpSocket client = udp::bind(host, 0)!!;
        defer (void)client.close();

        Token server_token = { .id = 1 };
        Token client_token = { .id = 2 };

        registry.register(&server, server_token, interest::READABLE)!!;
        registry.register(&client, client_token, interest::READABLE)!!;

        defer (void)registry.deregister(&server);
        defer (void)registry.deregister(&client);

        AddrInfo* ai = std::net::addrinfo(host, server.local_port()!!, family, os::SOCK_DGRAM)!!;

        defer os::freeaddrinfo(ai);

        client.connect(ai)!!;
        assert(client.peer_port()!! == server.local_port()!!);

        char[128] buffer;
        udp::DatagramAddress sender;

        // Empty socket must return WOULD_BLOCK.
        bool would_block;

        if (catch err = server.recv_from(buffer[..], &sender)) {
            would_block = err == io::WOULD_BLOCK;
        }

        assert(would_block);

        AddrInfo* client_ai = std::net::addrinfo(
            host,
            client.local_port()!!,
            family,
            os::SOCK_DGRAM
        )!!;
        defer os::freeaddrinfo(client_ai);

        // Verify message boundaries.
        assert(client.send("first")!! == 5);
        assert(client.send("second")!! == 6);

        assert(wait_readable(&poll, &events, server_token));

        sz n = udp_recv_wait(&poll, &events, &server, server_token, buffer[..], &sender);

        assert_bytes(buffer[0:(usz)n], "first");
        assert(sender.len == address_len);
        assert(client_ai.ai_addrlen == address_len);
        usz address_bytes = family == os::AF_INET6 ? 28 : 8;
        assert_bytes(
            ((char*)&sender.storage)[0:address_bytes],
            ((char*)client_ai.ai_addr)[0:address_bytes]
        );

        n = udp_recv_wait(&poll, &events, &server, server_token, buffer[..], &sender);

        assert_bytes(buffer[0:(usz)n], "second");

        // Verify zero-length datagram transmission.
        assert(client.send(buffer[0:0])!! == 0);

        n = udp_recv_wait(&poll, &events, &server, server_token, buffer[..], &sender);

        assert(n == 0);
        assert(sender.len == address_len);

        // Verify that the receive queue is drained.
        would_block = false;

        udp::DatagramAddress unused;

        if (catch err = server.recv_from(buffer[..], &unused)) {
            would_block = err == io::WOULD_BLOCK;
        }

        assert(would_block);

        // Reply using the captured sender address.
        assert(server.send_to("reply", &sender)!! == 5);

        assert(wait_readable(&poll, &events, client_token));

        n = udp_recv_wait(&poll, &events, &client, client_token, buffer[..], &unused);

        assert_bytes(buffer[0:(usz)n], "reply");
        assert(unused.len == address_len);

        // Verify repeated readiness after draining the queue.
        assert(client.send("again")!! == 5);

        assert(wait_readable(&poll, &events, server_token));

        n = udp_recv_wait(&poll, &events, &server, server_token, buffer[..], &sender);

        assert_bytes(buffer[0:(usz)n], "again");
        assert(sender.len == address_len);

        sender.len = (Socklen_t)(ulong[16]::size + 1);
        fault send_error;
        if (catch err = server.send_to("invalid", &sender)) send_error = err;
        assert(send_error == udp::INVALID_DATAGRAM_ADDRESS_LENGTH);
    };
}

fn void test_udp_round_trip() @test {
    check_udp_round_trip("127.0.0.1", os::AF_INET, 16);
}

// NOTE: Requires IPv6 loopback to be enabled.

fn void test_udp_ipv6_round_trip() @test {
    check_udp_round_trip("::1", os::AF_INET6, 28);
}

// Unix domain sockets
fn void test_unix_stream() @test {
    @tracker(; Allocator alloc) {
        poll::Poll poll = poll::init()!!;
        defer poll.close();

        poll::Registry* registry = poll.registry();

        events::Events events = events::init(alloc, 128);
        defer events.free(alloc);

        // Reject empty filesystem paths.

        bool invalid;

        if (catch unix_address::from_path("")) {
            invalid = true;
        }

        assert(invalid);

        // Reject paths exceeding sockaddr_un's capacity.

        char[109] long_path;

        foreach (&ch : long_path) {
            *ch = 'a';
        }

        invalid = false;

        if (catch unix_address::from_path((String)long_path[..])) {
            invalid = true;
        }

        assert(invalid);

        // Reject embedded null bytes in filesystem paths.

        invalid = false;

        if (catch unix_address::from_path("pollx\0test")) {
            invalid = true;
        }

        assert(invalid);

        // Abstract addresses require no filesystem cleanup.

        unix_address::UnixAddress address = unix_address::from_abstract("pollx-test-stream")!!;

        unix_listener::UnixListener listener = unix_listener::bind_at(address)!!;
        assert_fd_flags(listener.fd());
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

        unix_stream::UnixStream client = unix_stream::connect_at(address)!!;
        assert_fd_flags(client.fd());

        defer (void)client.close();

        assert(wait_readable(&poll, &events, listener_token));

        unix_stream::UnixStream server = listener.accept()!!;
        assert_fd_flags(server.fd());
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
        poll::Poll poll = poll::init()!!;
        defer poll.close();

        poll::Registry* registry = poll.registry();

        events::Events events = events::init(alloc, 128);
        defer events.free(alloc);

        unix_stream::UnixStream[2] streams = unix_stream::pair()!!;

        defer (void)streams[0].close();
        defer (void)streams[1].close();

        unix_datagram::UnixDatagram[2] datagrams = unix_datagram::pair()!!;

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
        poll::Poll poll = poll::init()!!;
        defer poll.close();

        poll::Registry* registry = poll.registry();

        events::Events events = events::init(alloc, 128);
        defer events.free(alloc);

        Token token = { .id = 42 };

        waker::Waker waker = waker::init(registry, token)!!;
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
        poll::Poll poll = poll::init()!!;
        defer poll.close();

        poll::Registry* registry = poll.registry();

        events::Events events = events::init(alloc, 128);
        defer events.free(alloc);

        unix_stream::UnixStream[2] streams = unix_stream::pair()!!;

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
    @tracker(; Allocator alloc) {
        poll::Poll poll = poll::init()!!;
        defer poll.close();

        events::Events events = events::init(alloc, 16);
        defer events.free(alloc);

        tcp::TcpStream[2] tcp = tcp_test_pair(&poll, &events);
        foreach (&stream : tcp) {
            stream.close()!!;
            assert(stream.fd() == -1);
            stream.close()!!;
        }
    };

    tcp::TcpListener listener = tcp::bind("127.0.0.1", 0)!!;

    assert(listener.fd() >= 0);
    listener.close()!!;
    assert(listener.fd() == -1);
    listener.close()!!;

    pollx::net::udp::UdpSocket udp = udp::bind("127.0.0.1", 0)!!;

    assert_fd_flags(udp.fd());
    udp.close()!!;
    assert(udp.fd() == -1);
    udp.close()!!;

    unix_stream::UnixStream[2] streams = unix_stream::pair()!!;

    foreach (&stream : streams) {
        assert_fd_flags(stream.fd());
        stream.close()!!;
        assert(stream.fd() == -1);
        stream.close()!!;
    }

    unix_datagram::UnixDatagram[2] datagrams = unix_datagram::pair()!!;

    foreach (&datagram : datagrams) {
        assert_fd_flags(datagram.fd());
        datagram.close()!!;
        assert(datagram.fd() == -1);
        datagram.close()!!;
    }

    unix_address::UnixAddress address = unix_address::from_abstract("pollx-test-close")!!;

    unix_listener::UnixListener unix_listener = unix_listener::bind_at(address)!!;

    assert(unix_listener.fd() >= 0);
    unix_listener.close()!!;
    assert(unix_listener.fd() == -1);
    unix_listener.close()!!;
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
        poll::Poll poll = poll::init()!!;
        defer poll.close();

        Token token = { .id = 42 };

        waker::Waker waker = waker::init(poll.registry(), token)!!;

        defer (void)waker.close();

        tcp::TcpListener listener = tcp::bind("127.0.0.1", 0)!!;

        defer (void)listener.close();

        pollx::net::udp::UdpSocket udp = udp::bind("127.0.0.1", 0)!!;

        defer (void)udp.close();

        unix_stream::UnixStream[2] streams = unix_stream::pair()!!;

        defer (void)streams[0].close();
        defer (void)streams[1].close();

        unix_datagram::UnixDatagram[2] datagrams = unix_datagram::pair()!!;

        defer (void)datagrams[0].close();
        defer (void)datagrams[1].close();
    }

    usz after = count_open_fds();

    assert(before == after, "File descriptor leak detected");
}

fn void test_tcp_bind_failure_cleanup() @test {
    tcp::TcpListener listener = tcp::bind("127.0.0.1", 0)!!;

    defer (void)listener.close();

    ushort port = listener.local_port()!!;

    usz before = count_open_fds();

    for (int i = 0; i < FAILURE_ITERATIONS; i++) {
        tcp::TcpListener? duplicate = tcp::bind("127.0.0.1", port);

        if (catch duplicate) continue;

        (void)duplicate.close();

        assert(false, "Duplicate TCP bind succeeded");
    }

    assert(count_open_fds() == before, "Failed TCP bind leaked descriptors");

    // The original listener must remain operational.
    assert(listener.local_port()!! == port);
}

fn void test_udp_bind_failure_cleanup() @test {
    pollx::net::udp::UdpSocket socket = udp::bind("127.0.0.1", 0)!!;

    defer (void)socket.close();

    ushort port = socket.local_port()!!;

    usz before = count_open_fds();

    for (int i = 0; i < FAILURE_ITERATIONS; i++) {
        pollx::net::udp::UdpSocket? duplicate = udp::bind("127.0.0.1", port);

        if (catch duplicate) {
            continue;
        }

        (void)duplicate.close();

        assert(false, "Duplicate UDP bind succeeded");
    }

    assert(count_open_fds() == before, "Failed UDP bind leaked descriptors");

    assert(socket.local_port()!! == port);
}

fn void test_unix_bind_failure_cleanup() @test {
    unix_address::UnixAddress address = unix_address::from_abstract("pollx-test-bind-failure")!!;

    unix_listener::UnixListener listener = unix_listener::bind_at(address)!!;

    defer (void)listener.close();

    usz before = count_open_fds();

    for (int i = 0; i < FAILURE_ITERATIONS; i++) {
        unix_listener::UnixListener? duplicate = unix_listener::bind_at(address);

        if (catch duplicate) {
            continue;
        }

        (void)duplicate.close();

        assert(false, "Duplicate Unix bind succeeded");
    }

    assert(count_open_fds() == before, "Failed Unix bind leaked descriptors");
}

fn void test_unix_datagram_bind_failure_cleanup() @test {
    unix_address::UnixAddress address = unix_address::from_abstract(
        "pollx-test-dgram-bind-failure"
    )!!;

    unix_datagram::UnixDatagram socket = unix_datagram::bind_at(address)!!;

    defer (void)socket.close();

    usz before = count_open_fds();

    for (int i = 0; i < FAILURE_ITERATIONS; i++) {
        unix_datagram::UnixDatagram? duplicate = unix_datagram::bind_at(address);

        if (catch duplicate) {
            continue;
        }

        (void)duplicate.close();

        assert(false, "Duplicate Unix datagram bind succeeded");
    }

    assert(count_open_fds() == before, "Failed Unix datagram bind leaked descriptors");
}

fn void test_unix_connect_failure_cleanup() @test {
    unix_address::UnixAddress address = unix_address::from_abstract(
        "pollx-test-nonexistent-listener"
    )!!;

    usz before = count_open_fds();

    for (int i = 0; i < FAILURE_ITERATIONS; i++) {
        unix_stream::UnixStream? stream = unix_stream::connect_at(address);

        if (catch stream) {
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
            poll::Poll poll = poll::init()!!;
            defer poll.close();

            poll::Registry* registry = poll.registry();

            events::Events events = events::init(alloc, 16);
            defer events.free(alloc);

            // Reserve a local TCP port, then release it.

            tcp::TcpListener listener = tcp::bind("127.0.0.1", 0)!!;

            ushort port = listener.local_port()!!;

            listener.close()!!;

            tcp::TcpStream? pending = pollx::net::tcp::connect("127.0.0.1", port);

            if (catch pending) {
                // Immediate connection failure is also possible.
                // No descriptor should escape the constructor.
            } else {
                tcp::TcpStream stream = pending;

                defer (void)stream.close();

                Token token = { .id = 1 };

                registry.register(&stream, token, interest::WRITABLE)!!;

                defer (void)registry.deregister(&stream);

                assert(wait_writable(&poll, &events, token));

                bool connection_failed;

                if (catch stream.check_connection()) {
                    connection_failed = true;
                }

                assert(connection_failed, "Expected TCP connection failure");

                assert(stream.fd() >= 0);
            }
        }

        assert(count_open_fds() == before, "Failed TCP connection leaked descriptors");
    };
}

fn void test_invalid_sourcefd_registration() @test {
    @tracker(; Allocator alloc) {
        poll::Poll poll = poll::init()!!;
        defer poll.close();

        poll::Registry* registry = poll.registry();

        unix::SourceFd source = {
            .fd = -1,
        };

        Token token = { .id = 1 };

        usz before = count_open_fds();

        for (int i = 0; i < FAILURE_ITERATIONS; i++) {
            bool failed;

            if (catch registry.register(&source, token, interest::READABLE)) {
                failed = true;
            }

            assert(failed);
        }

        assert(count_open_fds() == before);

        unix_stream::UnixStream[2] streams = unix_stream::pair()!!;
        defer (void)streams[0].close();
        defer (void)streams[1].close();

        source.fd = streams[0].fd();
        registry.register(&source, token, interest::READABLE)!!;
        registry.deregister(&source)!!;
    };
}

const int CAPACITY_TEST_SOURCES = 16;

fn void check_events_capacity(usz capacity) {
    @tracker(; Allocator alloc) {
        poll::Poll poll = poll::init()!!;
        defer poll.close();

        poll::Registry* registry = poll.registry();

        events::Events events = events::init(alloc, capacity);
        defer events.free(alloc);

        unix_datagram::UnixDatagram[2][CAPACITY_TEST_SOURCES] pairs;

        bool[CAPACITY_TEST_SOURCES] seen;

        int created;

        defer {
            for (int i = 0; i < created; i++) {
                (void)pairs[i][0].close();
                (void)pairs[i][1].close();
            }
        }

        for (int i = 0; i < CAPACITY_TEST_SOURCES; i++) {
            pairs[i] = unix_datagram::pair()!!;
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
            assert(events.capacity() == capacity);

            for (usz j = 0; j < events.len(); j++) {
                event::Event ev = events.get(j)!!;

                if (!ev.is_readable()) continue;

                int index = (int)ev.token().id - 1;

                assert(index >= 0);
                assert(index < CAPACITY_TEST_SOURCES);

                assert(!seen[index], "Duplicate readiness for drained source");

                sz n = pairs[index][0].recv(buffer[..])!!;

                assert_bytes(buffer[0:(usz)n], "x");

                seen[index] = true;
                received++;
            }
        }

        assert(received == CAPACITY_TEST_SOURCES, "Readiness events were lost");

        // All queues have been drained.

        poll.poll(&events, SHORT_TIMEOUT)!!;

        assert(events.len() == 0);
    };
}

fn void test_events_capacity_overflow() @test {
    check_events_capacity(1);
    check_events_capacity(4);
}

fn void test_udp_peek() @test {
    @tracker(; Allocator alloc) {
        poll::Poll poll = poll::init()!!;
        defer poll.close();

        poll::Registry* registry = poll.registry();

        events::Events events = events::init(alloc, 16);
        defer events.free(alloc);

        pollx::net::udp::UdpSocket server = udp::bind("127.0.0.1", 0)!!;

        defer (void)server.close();

        pollx::net::udp::UdpSocket client = udp::bind("127.0.0.1", 0)!!;

        defer (void)client.close();

        AddrInfo* ai = std::net::addrinfo(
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
        udp::DatagramAddress sender;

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
        poll::Poll poll = poll::init()!!;
        defer poll.close();

        poll::Registry* registry = poll.registry();

        events::Events events = events::init(alloc, 16);
        defer events.free(alloc);

        unix_stream::UnixStream[2] streams = unix_stream::pair()!!;

        defer (void)streams[1].close();

        Token old_token = { .id = 1 };
        Token new_token = { .id = 2 };

        registry.register(&streams[0], old_token, interest::READABLE)!!;

        int old_fd = streams[0].fd();

        streams[0].close()!!;

        assert(streams[0].fd() == -1);

        unix_stream::UnixStream[2] replacement = unix_stream::pair()!!;

        defer (void)replacement[0].close();
        defer (void)replacement[1].close();

        // Run serially: dup2 deliberately reuses a process-local FD.
        int reused_fd = -1;
        if (replacement[0].fd() != old_fd && replacement[1].fd() != old_fd) {
            assert(test_fcntl(old_fd, TEST_F_GETFD) == -1);
            reused_fd = test_dup2(replacement[0].fd(), old_fd);
            assert(reused_fd == old_fd);
        }
        defer if (reused_fd >= 0) (void)test_close(reused_fd);

        registry.register(&replacement[0], new_token, interest::READABLE)!!;

        defer (void)registry.deregister(&replacement[0]);

        // Closing the old source again must not affect
        // the replacement socket or its registration.

        streams[0].close()!!;

        assert(test_fcntl(old_fd, TEST_F_GETFD) >= 0);
        assert(replacement[1].write("new")!! == 3);

        poll.poll(&events, TEST_TIMEOUT)!!;

        assert(has_readable(&events, new_token));
        assert(!has_readable(&events, old_token));

        char[16] buffer;

        sz n = replacement[0].read(buffer[..])!!;

        assert_bytes(buffer[0:(usz)n], "new");
    };
}

// ABI

fn void test_native_abi() @test {
    $assert(raw_event::RawEvent::size == 12);
    $assert(raw_event::RawEvent::alignment == 1);

    raw_event::RawEvent ev;

    usz base = (usz)&ev;

    assert((usz)&ev.events - base == 0);
    assert((usz)&ev.data - base == 4);

    $assert(unix_socket::UnixSockAddr::size == 110);
    $assert(unix_socket::UnixSockAddr::alignment == 2);

    unix_socket::UnixSockAddr unix_addr;

    base = (usz)&unix_addr;

    assert((usz)&unix_addr.family - base == 0);
    assert((usz)&unix_addr.path - base == 2);
    assert(unix_addr.path.len == 108);

    $assert(ulong[16]::size == 128);
    $assert(ulong[16]::alignment == 8);
    $assert(Socklen_t::size == 4);
    $assert(Socklen_t::alignment == 4);

    udp::DatagramAddress addr;

    base = (usz)&addr;

    assert((usz)&addr.storage - base == 0);
    assert((usz)&addr.len - base == 128);

    assert((usz)&addr.storage % 8 == 0);
    assert((usz)addr.ptr() == (usz)&addr.storage);
}

// Unix address construction

fn void test_unix_filesystem_address_layout() @test {
    String path = "/tmp/pollx.sock";

    unix_address::UnixAddress address = unix_address::from_path(path)!!;

    assert(address.inner.addr.family == (ushort)os::AF_UNIX);

    assert(address.inner.len == 2 + path.len + 1);

    assert_bytes(address.inner.addr.path[0:path.len], path);

    assert(address.inner.addr.path[path.len] == 0);

    char[108] max_path;
    foreach (&ch : max_path) {
        *ch = 'a';
    }
    address = unix_address::from_path((String)max_path[0:107])!!;
    assert(address.inner.len == 110);
    assert(address.inner.addr.path[107] == 0);
    bool rejected;
    if (catch unix_address::from_path((String)max_path[..])) {
        rejected = true;
    }
    assert(rejected);
}

fn void test_unix_abstract_address_layout() @test {
    char[] name = "pollx-test";

    unix_address::UnixAddress address = unix_address::from_abstract(name)!!;

    assert(address.inner.addr.family == (ushort)os::AF_UNIX);

    assert(address.inner.len == 2 + 1 + name.len);
    assert(address.inner.addr.path[0] == 0);

    assert_bytes(address.inner.addr.path[1:name.len], name);

    char[108] max_name;
    foreach (&ch : max_name) {
        *ch = 'a';
    }
    address = unix_address::from_abstract(max_name[0:107])!!;
    assert(address.inner.len == 110);
    assert(address.inner.addr.path[107] == 'a');
    bool rejected;
    if (catch unix_address::from_abstract(max_name[..])) {
        rejected = true;
    }
    assert(rejected);
}

// Abstract address identity

fn void test_unix_abstract_address_identity() @test {
    @tracker(; Allocator alloc) {
        poll::Poll poll = poll::init()!!;
        defer poll.close();

        poll::Registry* registry = poll.registry();

        events::Events events = events::init(alloc, 16);
        defer events.free(alloc);

        unix_address::UnixAddress first_address = unix_address::from_abstract(
            "pollx-test-identity"
        )!!;

        unix_address::UnixAddress second_address = unix_address::from_abstract(
            "pollx-test-identity\0"
        )!!;

        // A trailing NUL is part of an abstract name.

        assert(second_address.inner.len == first_address.inner.len + 1);

        unix_datagram::UnixDatagram first = unix_datagram::bind_at(first_address)!!;

        defer (void)first.close();

        // These addresses must be considered distinct.

        unix_datagram::UnixDatagram second = unix_datagram::bind_at(second_address)!!;

        defer (void)second.close();

        assert(first.fd() != second.fd());

        Token first_token  = { .id = 1 };
        Token second_token = { .id = 2 };

        registry.register(&first, first_token, interest::READABLE)!!;

        registry.register(&second, second_token, interest::READABLE)!!;

        defer (void)registry.deregister(&first);
        defer (void)registry.deregister(&second);

        char[32] buffer;
        unix_address::UnixAddress sender;

        // Send to the first address.

        assert(second.send_to("first", &first_address)!! == 5);

        assert(wait_readable(&poll, &events, first_token));

        sz n = first.recv_from(buffer[..], &sender)!!;

        assert_bytes(buffer[0:(usz)n], "first");

        assert(sender.inner.len == second_address.inner.len);

        // Reply using the captured sender address.

        assert(first.send_to("second", &sender)!! == 6);

        assert(wait_readable(&poll, &events, second_token));

        n = second.recv_from(buffer[..], &sender)!!;

        assert_bytes(buffer[0:(usz)n], "second");

        assert(sender.inner.len == first_address.inner.len);

        sender.inner.len = (Socklen_t)(unix_socket::UnixSockAddr::size + 1);
        fault send_error;
        if (catch err = second.send_to("invalid", &sender)) send_error = err;
        assert(send_error == unix_address::INVALID_UNIX_ADDRESS_LENGTH);

        assert(second.send_to("again", &first_address)!! == 5);
        assert(wait_readable(&poll, &events, first_token));
        n = first.recv_from(buffer[..], &sender)!!;
        assert_bytes(buffer[0:(usz)n], "again");
    };
}

// IPv4 address construction

fn void test_ipv4_address_construction() @test {
    pollx::net::address::SocketAddress address = pollx::net::address::ipv4("127.0.0.1", 8080)!!;

    assert(address.port == 8080);
    assert(address.scope_id == 0);

    // Unspecified address and ephemeral port.

    address = pollx::net::address::ipv4("0.0.0.0", 0)!!;

    assert(address.port == 0);
    assert(address.scope_id == 0);

    // Maximum port and broadcast address.

    address = pollx::net::address::ipv4("255.255.255.255", 65535)!!;

    assert(address.port == 65535);
    assert(address.scope_id == 0);

    // Invalid IPv4 octet.

    bool failed;

    if (catch pollx::net::address::ipv4("256.0.0.1", 8080)) {
        failed = true;
    }

    assert(failed);

    // IPv6 address passed to the IPv4 constructor.

    failed = false;

    if (catch pollx::net::address::ipv4("::1", 8080)) {
        failed = true;
    }

    assert(failed);

    // Empty address.

    failed = false;

    if (catch pollx::net::address::ipv4("", 8080)) {
        failed = true;
    }

    assert(failed);

    // Malformed address.

    failed = false;

    if (catch pollx::net::address::ipv4("127.0.0.invalid", 8080)) {
        failed = true;
    }

    assert(failed);
}

// Linux test-only bindings

alias TestThreadFn = fn void*(void* arg);
alias TestSignalFn = fn void(int signal_number);

struct TestTimespec {
    long tv_sec;
    long tv_nsec;
}

extern fn int test_clock_gettime(int clock_id, TestTimespec* value) @cname("clock_gettime");

extern fn int test_nanosleep(TestTimespec* request, TestTimespec* remaining) @cname("nanosleep");

extern fn int test_pthread_create(
    ulong* thread,
    void* attributes,
    TestThreadFn callback,
    void* arg
) @cname("pthread_create");

extern fn int test_pthread_join(ulong thread, void** result) @cname("pthread_join");

extern fn ulong test_pthread_self() @cname("pthread_self");

extern fn int test_pthread_kill(ulong thread, int signal_number) @cname("pthread_kill");

extern fn TestSignalFn test_signal(int signal_number, TestSignalFn handler) @cname("signal");

extern fn int test_unlink(ZString path) @cname("unlink");

extern fn int test_access(ZString path, int mode) @cname("access");

extern fn char* test_mkdtemp(char* path) @cname("mkdtemp");

extern fn int test_rmdir(ZString path) @cname("rmdir");

extern fn int test_dup2(int oldfd, int newfd) @cname("dup2");

extern fn int test_close(int fd) @cname("close");

extern fn int test_fcntl(int fd, int command, ...) @cname("fcntl");

const int TEST_CLOCK_MONOTONIC = 1;
const int TEST_SIGUSR1         = 10;
const int TEST_F_GETFD         = 1;
const int TEST_F_GETFL         = 3;
const int TEST_FD_CLOEXEC      = 1;
const int TEST_O_NONBLOCK      = 0x800;

const long TEST_MS     = 1_000_000;
const long TEST_SECOND = 1_000_000_000;

// Helpers

fn long monotonic_ns() {
    TestTimespec value;

    assert(test_clock_gettime(TEST_CLOCK_MONOTONIC, &value) == 0);

    return value.tv_sec * TEST_SECOND + value.tv_nsec;
}

fn void sleep_ns(long duration) {
    TestTimespec request = {
        .tv_sec = duration / TEST_SECOND,
        .tv_nsec = duration % TEST_SECOND,
    };

    TestTimespec remaining;

    while (test_nanosleep(&request, &remaining) != 0) {
        request = remaining;
    }
}

fn void assert_fd_flags(int fd) {
    assert(fd >= 0);

    int descriptor_flags = test_fcntl(fd, TEST_F_GETFD);

    int status_flags = test_fcntl(fd, TEST_F_GETFL);

    assert(descriptor_flags >= 0);
    assert(status_flags >= 0);

    assert((descriptor_flags & TEST_FD_CLOEXEC) != 0, "Descriptor is missing FD_CLOEXEC");

    assert((status_flags & TEST_O_NONBLOCK) != 0, "Descriptor is missing O_NONBLOCK");
}

fn void test_poll_timeout() @test {
    @tracker(; Allocator alloc) {
        poll::Poll poll = poll::init()!!;
        defer poll.close();

        events::Events events = events::init(alloc, 16);
        defer events.free(alloc);

        unix_datagram::UnixDatagram[2] pair = unix_datagram::pair()!!;

        defer (void)pair[0].close();
        defer (void)pair[1].close();

        poll::Registry* registry = poll.registry();

        Token token = { .id = 1 };

        registry.register(&pair[0], token, interest::READABLE)!!;

        defer (void)registry.deregister(&pair[0]);

        assert(registry != null);
        assert(events.capacity() == 16);
        assert(events.len() == 0);

        long[4] timeouts = { 100_000, 999_999, 1_500_000, SHORT_TIMEOUT };
        foreach (timeout : timeouts) {
            long start = monotonic_ns();
            poll.poll(&events, timeout)!!;
            assert(monotonic_ns() - start >= timeout);
            assert(events.len() == 0);
        }

        events::Events empty = events::init(alloc, 0);
        defer empty.free(alloc);

        fault poll_error;
        if (catch err = poll.poll(&empty, 0)) poll_error = err;
        assert(poll_error == poll::INVALID_EVENT_CAPACITY);
        assert(empty.len() == 0);

        fault index_error;
        if (catch err = events.get(0)) index_error = err;
        assert(index_error == events::EVENT_INDEX_OUT_OF_BOUNDS);

        // Zero timeout with no ready sources.

        poll.poll(&events, 0)!!;

        assert(events.len() == 0);

        // Unix socketpair transmission makes data
        // available directly to the receiving socket.

        assert(pair[1].send("ready")!! == 5);

        // Zero timeout must still return ready events.

        poll.poll(&events, 0)!!;

        assert(has_readable(&events, token));
        assert(events.len() == 1);
        fault second_index_error;
        if (catch err = events.get(1)) second_index_error = err;
        assert(second_index_error == events::EVENT_INDEX_OUT_OF_BOUNDS);

        char[16] buffer;

        sz n = pair[0].recv(buffer[..])!!;

        assert_bytes(buffer[0:(usz)n], "ready");

        poll.poll(&events, 0)!!;
        assert(events.len() == 0);

        assert(pair[1].send("large")!! == 5);
        poll.poll(&events, long::max)!!;
        assert(has_readable(&events, token));
        n = pair[0].recv(buffer[..])!!;
        assert_bytes(buffer[0:(usz)n], "large");
    };
}

// Filesystem Unix sockets

fn void test_unix_filesystem_stream() @test {
    @tracker(; Allocator alloc) {
        // mkdtemp provides a unique directory so the test
        // cannot interfere with an existing socket path.

        char[64] directory = { };

        char[] template = "/tmp/pollx-stream-XXXXXX";

        foreach (i, ch : template) {
            directory[i] = ch;
        }

        assert(test_mkdtemp(&directory) != null);

        defer (void)test_rmdir((ZString)&directory);

        char[108] path_buffer = { };

        foreach (i, ch : template) {
            path_buffer[i] = directory[i];
        }

        char[] suffix = "/socket";

        foreach (i, ch : suffix) {
            path_buffer[template.len + i] = ch;
        }

        usz path_len = template.len + suffix.len;

        String path = (String)path_buffer[0:path_len];

        ZString native_path = (ZString)&path_buffer;

        defer (void)test_unlink(native_path);

        poll::Poll poll = poll::init()!!;
        defer poll.close();

        events::Events events = events::init(alloc, 16);
        defer events.free(alloc);

        poll::Registry* registry = poll.registry();

        unix_listener::UnixListener listener = unix_listener::bind(path)!!;

        defer (void)listener.close();

        // Binding must create the filesystem entry.

        assert(test_access(native_path, 0) == 0);

        Token listener_token = { .id = 1 };
        Token server_token   = { .id = 2 };
        Token client_token   = { .id = 3 };

        registry.register(&listener, listener_token, interest::READABLE)!!;

        unix_stream::UnixStream client = unix_stream::connect(path)!!;

        defer (void)client.close();

        assert(wait_readable(&poll, &events, listener_token));

        unix_stream::UnixStream server = listener.accept()!!;

        defer (void)server.close();

        registry.register(&server, server_token, interest::READABLE)!!;

        registry.register(&client, client_token, interest::READABLE)!!;

        defer (void)registry.deregister(&server);
        defer (void)registry.deregister(&client);

        assert(client.write("request")!! == 7);

        assert(wait_readable(&poll, &events, server_token));

        char[128] buffer;

        sz n = server.read(buffer[..])!!;

        assert_bytes(buffer[0:(usz)n], "request");

        assert(server.write("reply")!! == 5);

        assert(wait_readable(&poll, &events, client_token));

        n = client.read(buffer[..])!!;

        assert_bytes(buffer[0:(usz)n], "reply");

        registry.deregister(&listener)!!;

        listener.close()!!;

        // POSIX/Mio-style ownership:
        // closing the listener does not unlink the path.

        assert(test_access(native_path, 0) == 0);

        assert(test_unlink(native_path) == 0);

        assert(test_access(native_path, 0) != 0);
    };
}

fn void test_unix_filesystem_datagram() @test {
    @tracker(; Allocator alloc) {
        char[64] directory = { };

        char[] template = "/tmp/pollx-dgram-XXXXXX";

        foreach (i, ch : template) {
            directory[i] = ch;
        }

        assert(test_mkdtemp(&directory) != null);

        defer (void)test_rmdir((ZString)&directory);

        char[108] server_path = { };
        char[108] client_path = { };

        for (usz i = 0; i < template.len; i++) {
            server_path[i] = directory[i];
            client_path[i] = directory[i];
        }

        char[] server_suffix = "/server";
        char[] client_suffix = "/client";

        foreach (i, ch : server_suffix) {
            server_path[template.len + i] = ch;
        }

        foreach (i, ch : client_suffix) {
            client_path[template.len + i] = ch;
        }

        usz server_len = template.len + server_suffix.len;

        usz client_len = template.len + client_suffix.len;

        ZString native_server = (ZString)&server_path;

        ZString native_client = (ZString)&client_path;

        defer (void)test_unlink(native_server);
        defer (void)test_unlink(native_client);

        unix_address::UnixAddress server_address = unix_address::from_path(
            (String)server_path[0:server_len]
        )!!;

        unix_address::UnixAddress client_address = unix_address::from_path(
            (String)client_path[0:client_len]
        )!!;

        poll::Poll poll = poll::init()!!;
        defer poll.close();

        events::Events events = events::init(alloc, 16);
        defer events.free(alloc);

        poll::Registry* registry = poll.registry();

        unix_datagram::UnixDatagram server = unix_datagram::bind_at(server_address)!!;

        defer (void)server.close();

        unix_datagram::UnixDatagram client = unix_datagram::bind_at(client_address)!!;

        defer (void)client.close();

        assert(test_access(native_server, 0) == 0);
        assert(test_access(native_client, 0) == 0);

        Token server_token = { .id = 1 };
        Token client_token = { .id = 2 };

        registry.register(&server, server_token, interest::READABLE)!!;

        registry.register(&client, client_token, interest::READABLE)!!;

        assert(client.send_to("request", &server_address)!! == 7);

        assert(wait_readable(&poll, &events, server_token));

        char[128] buffer;
        unix_address::UnixAddress sender;

        sz n = server.recv_from(buffer[..], &sender)!!;

        assert_bytes(buffer[0:(usz)n], "request");

        assert(sender.inner.len == client_address.inner.len);

        assert_bytes(sender.inner.addr.path[0:client_len], client_path[0:client_len]);

        assert(sender.inner.addr.path[client_len] == 0);

        // Reply using the captured filesystem address.

        assert(server.send_to("reply", &sender)!! == 5);

        assert(wait_readable(&poll, &events, client_token));

        n = client.recv_from(buffer[..], &sender)!!;

        assert_bytes(buffer[0:(usz)n], "reply");

        registry.deregister(&server)!!;
        registry.deregister(&client)!!;

        server.close()!!;
        client.close()!!;

        // Application owns filesystem cleanup.

        assert(test_access(native_server, 0) == 0);
        assert(test_access(native_client, 0) == 0);

        assert(test_unlink(native_server) == 0);
        assert(test_unlink(native_client) == 0);

        assert(test_access(native_server, 0) != 0);
        assert(test_access(native_client, 0) != 0);
    };
}

// Borrowed descriptor ownership

fn void test_sourcefd_selector_close() @test {
    unix_stream::UnixStream[2] streams = unix_stream::pair()!!;

    defer (void)streams[0].close();
    defer (void)streams[1].close();

    int original_fd = streams[0].fd();

    {
        poll::Poll poll = poll::init()!!;
        defer poll.close();

        unix::SourceFd source = {
            .fd = original_fd,
        };

        Token token = { .id = 1 };

        poll.registry().register(&source, token, interest::READABLE)!!;

        // Intentionally do not deregister.
        // Destroying the selector must not close the
        // borrowed descriptor.
    }

    assert(test_fcntl(original_fd, TEST_F_GETFD) >= 0);

    assert(streams[1].write("alive")!! == 5);

    char[16] buffer;

    sz n = streams[0].read(buffer[..])!!;

    assert_bytes(buffer[0:(usz)n], "alive");
}

// Cross-thread waker

struct TestWakeContext {
    waker::Waker* waker;
    long delay;
    fault error;
}

fn void* test_wake_worker(void* arg) {
    TestWakeContext* context = (TestWakeContext*)arg;

    sleep_ns(context.delay);

    if (catch err = context.waker.wake()) {
        context.error = err;
    }

    return null;
}

fn void test_waker_blocked_poll() @test {
    @tracker(; Allocator alloc) {
        poll::Poll poll = poll::init()!!;
        defer poll.close();

        events::Events events = events::init(alloc, 16);
        defer events.free(alloc);

        Token token = { .id = 42 };

        waker::Waker waker = waker::init(poll.registry(), token)!!;

        defer (void)waker.close();

        TestWakeContext context = {
            .waker = &waker,
            .delay = 100 * TEST_MS,
        };

        ulong worker;

        assert(test_pthread_create(&worker, null, &test_wake_worker, &context) == 0);

        long start = monotonic_ns();

        // The worker wakes us while poll is expected
        // to be waiting inside epoll_wait.

        fault poll_error;

        if (catch err = poll.poll(&events, 3 * TEST_SECOND)) {
            poll_error = err;
        }

        long elapsed = monotonic_ns() - start;

        // Always join the worker before handling the polling fault.
        assert(test_pthread_join(worker, null) == 0);

        assert(!poll_error, "Polling failed");
        assert(!context.error, "Waker failed");

        assert(has_readable(&events, token));

        assert(elapsed < 3 * TEST_SECOND, "Poll was not interrupted by the waker");

        // Verify normal reuse after a cross-thread wake.

        poll.poll(&events, SHORT_TIMEOUT)!!;

        assert(events.len() == 0);

        waker.wake()!!;

        assert(wait_readable(&poll, &events, token));
    };
}

// EINTR handling

struct TestInterruptContext {
    ulong target;
    long delay;
    int result;
}

fn void test_interrupt_handler(int signal_number) {
    // Deliberately empty signal handler.
}

fn void* test_interrupt_worker(void* arg) {
    TestInterruptContext* context = (TestInterruptContext*)arg;

    sleep_ns(context.delay);

    context.result = test_pthread_kill(context.target, TEST_SIGUSR1);

    return null;
}

fn void test_poll_interrupted() @test {
    @tracker(; Allocator alloc) {
        poll::Poll poll = poll::init()!!;
        defer poll.close();

        events::Events events = events::init(alloc, 16);
        defer events.free(alloc);

        Token token = { .id = 1 };

        waker::Waker waker = waker::init(poll.registry(), token)!!;

        defer (void)waker.close();

        TestSignalFn previous = test_signal(TEST_SIGUSR1, &test_interrupt_handler);

        assert((usz)previous != (usz)-1);

        defer (void)test_signal(TEST_SIGUSR1, previous);

        TestInterruptContext context = {
            .target = test_pthread_self(),
            .delay = 100 * TEST_MS,
        };

        ulong worker;

        assert(test_pthread_create(&worker, null, &test_interrupt_worker, &context) == 0);

        fault poll_error;
        if (catch err = poll.poll(&events, 500 * TEST_MS)) {
            poll_error = err;
        }

        assert(test_pthread_join(worker, null) == 0);
        assert(context.result == 0);
        assert(poll_error == io::INTERRUPTED);

        assert(events.len() == 0);

        // An interrupted poll must not corrupt
        // the selector or its registrations.

        waker.wake()!!;

        assert(wait_readable(&poll, &events, token));
    };
}
