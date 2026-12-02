module pollx::source;

import pollx::poll;
import pollx::token;
import pollx::interest;

faultdef SOURCE_ALREADY_REGISTERED, SOURCE_NOT_REGISTERED, SOURCE_DIFFERENT_REGISTRY;

interface Source {
    <*
     Register this source with the supplied registry, token and readiness interests.
    *>
    fn void? register(
        Registry* registry,
        Token token,
        Interest interests
    );

    <*
     Update an existing source registration with a new token or readiness interests.
    *>
    fn void? reregister(
        Registry* registry,
        Token token,
        Interest interests
    );

    <*
     Remove this source from the registry without taking ownership of its descriptor.
    *>
    fn void? deregister(Registry* registry);
}
