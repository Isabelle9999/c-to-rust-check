#ifndef STATE_H
#define STATE_H

#define STATE_MODE 2
#define CLAMP(x, lo, hi) ((x) < (lo) ? (lo) : (x) > (hi) ? (hi) : (x))

extern int state_total;
extern int state_steps;

int state_step(int v);
int state_mix(int v);

#endif
