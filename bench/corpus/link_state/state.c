#include "state.h"

int state_total;
int state_steps = 0;

/* this unit's last step */
static int last;

int state_step(int v) {
    int c = CLAMP(v, -20, 20);
    state_total += c;
    state_steps++;
    last = c;
    return last;
}

#if STATE_MODE > 1
int state_mix(int v) {
    return v * STATE_MODE + last;
}
#else
int state_mix(int v) {
    return v + last;
}
#endif
