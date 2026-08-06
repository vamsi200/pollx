module pollx;
import std::io;
import interest;
import std::core::string;
import event;
import token;
import events;

fn int main(String[] args) {
    // io::printn(interest::READABLE);
    // io::printn(interest::WRITABLE);
    // 
    // Interest inter = interest::READABLE;
    // 
    // Interest s = inter.with(interest::WRITABLE);
    // 

    Interest inter = interest::AIO | interest::WRITABLE;
    io::printn(Event::size);
    io::printn(Token::size);
    io::printn(inter.to_string());

    Event[] event;

    LibcAllocator libc;

    Events e;
    Events ev = e.init(&libc, 10);
    
    foreach (val : ev.events) {
        io::printn(val);
    }
    defer ev.free(&libc);

    return 0;
}
