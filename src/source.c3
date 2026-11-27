module pollx::event;

import pollx;
import token;
import interest;

interface Source {
    fn void? register(
        Registry* registry,
        Token token,
        Interest interests
    );

    fn void? reregister(
        Registry* registry,
        Token token,
        Interest interests
    );

    fn void? deregister(Registry* registry);
}
