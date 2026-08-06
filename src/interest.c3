module interest;

typedef Interest = char;

const Interest READABLE = (Interest)0b00000001;
const Interest WRITABLE = (Interest)0b00000010;
const Interest AIO      = (Interest)0b00000100;
const Interest LIO      = (Interest)0b00001000;
const Interest PRIORITY = (Interest)0b00010000;

struct FlagName {
    Interest flag;
    String name;
}

const FlagName[] FLAGS = {
    { READABLE, "READABLE" },
    { WRITABLE, "WRITABLE" },
    { AIO, "AIO" },
    { LIO, "LIO" },
    { PRIORITY, "PRIORITY" },
};

fn String Interest.to_string(self) {
    bool first = true;
    DString sb;

    foreach (f : FLAGS) {
        if (!self.contains(f.flag)) continue;

        if (!first) sb.append(" | ");

        sb.append(f.name);
        first = false;
    }

    return sb.str_view();
}

fn Interest Interest.with(self, Interest other) {
    return self | other;
}

fn Interest Interest.without(self, Interest other) {
    return self & ~other;
}

fn bool Interest.contains(self, Interest other) {
    return (self & other) == other;
}

fn bool Interest.is_empty(self) {
    return self == (Interest)0;
}

fn bool Interest.is_readable(self) {
    return self.contains(READABLE);
}

fn bool Interest.is_writable(self) {
    return self.contains(WRITABLE);
}

fn bool Interest.is_aio(self) {
    return self.contains(AIO);
}

fn bool Interest.is_lio(self) {
    return self.contains(LIO);
}

fn bool Interest.is_priority(&self) {
    return self.contains(PRIORITY);
}

fn Interest Interest.toggle(self, Interest other) {
    return self ^ other;
}

fn bool Interest.intersects(self, Interest other) {
    return (self & other) != (Interest)0;
}
