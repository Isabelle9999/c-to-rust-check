/* surface | link_state | int link_state(int a) */
/* hand-written: a small accumulator whose state lives in its own unit,
   the running total and step count shared through extern declarations in
   a header and defined there, one of them by a tentative definition; each
   unit keeps its own last value under one internal name, both clamp
   through the header's function-like macro, and the header's mode picks
   the mixing step in one unit and the round count in the other */
#include "state.h"

/* this unit's last mix */
static int last = 7;

#ifdef STATE_MODE
#define ROUNDS (STATE_MODE + 3)
#else
#define ROUNDS 1
#endif

int link_state(int a) {
    int acc = 0;
    for (int i = 0; i < ROUNDS; i++) {
        int r = state_step(a - i * 9);
        acc = acc * 3 + state_mix(r) - last;
        last = CLAMP(acc, -100, 100);
    }
    return acc * 1000 + state_total * 10 + state_steps;
}
