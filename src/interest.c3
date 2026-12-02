module pollx::interest;

typedef Interest = char;

const Interest READABLE = (Interest)0b00000001;
const Interest WRITABLE = (Interest)0b00000010;
const Interest AIO      = (Interest)0b00000100;
const Interest LIO      = (Interest)0b00001000;
const Interest PRIORITY = (Interest)0b00010000;

struct FlagName @private {
    Interest flag;
    String name;
}

const FlagName[] FLAGS @private = {
    { READABLE, "READABLE" },
    { WRITABLE, "WRITABLE" },
    { AIO, "AIO" },
    { LIO, "LIO" },
    { PRIORITY, "PRIORITY" },
};

<*
 Format the set of interest flags as a readable string separated by vertical bars.
*>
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

<*
 Return a new interest mask containing the flags from both masks.
 @param other : `Interest mask to combine, compare or remove.`
 @return `Resulting interest mask.`
*>
fn Interest Interest.with(self, Interest other) {
    return self | other;
}

<*
 Return a new interest mask with all flags in other removed.
 @param other : `Interest mask to combine, compare or remove.`
 @return `Resulting interest mask.`
*>
fn Interest Interest.without(self, Interest other) {
    return self & ~other;
}

<*
 Return whether this mask contains every flag in other.
 @param other : `Interest mask to combine, compare or remove.`
 @return `True when the described condition holds.`
*>
fn bool Interest.contains(self, Interest other) {
    return (self & other) == other;
}

<*
 Return whether no readiness interest flags are set.
 @return `True when no events or flags are present.`
*>
fn bool Interest.is_empty(self) {
    return self == (Interest)0;
}

<*
 Return whether read readiness is requested.
 @return `True when the described condition holds.`
*>
fn bool Interest.is_readable(self) {
    return self.contains(READABLE);
}

<*
 Return whether write readiness is requested.
 @return `True when the described condition holds.`
*>
fn bool Interest.is_writable(self) {
    return self.contains(WRITABLE);
}

<*
 Return whether asynchronous I/O completion interest is set. This is not mapped to an epoll
 flag.
 @return `True when the described condition holds.`
*>
fn bool Interest.is_aio(self) {
    return self.contains(AIO);
}

<*
 Return whether list I/O completion interest is set. This is not mapped to an epoll flag.
 @return `True when the described condition holds.`
*>
fn bool Interest.is_lio(self) {
    return self.contains(LIO);
}

<*
 Return whether priority readiness is requested.
 @return `True when the described condition holds.`
*>
fn bool Interest.is_priority(&self) {
    return self.contains(PRIORITY);
}

<*
 Return a new interest mask with the flags in other toggled.
 @param other : `Interest mask to combine, compare or remove.`
 @return `Resulting interest mask.`
*>
fn Interest Interest.toggle(self, Interest other) {
    return self ^ other;
}

<*
 Return whether the two interest masks have at least one flag in common.
 @param other : `Interest mask to combine, compare or remove.`
 @return `True when the described condition holds.`
*>
fn bool Interest.intersects(self, Interest other) {
    return (self & other) != (Interest)0;
}
