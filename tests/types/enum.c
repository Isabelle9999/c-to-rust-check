typedef enum direction { NORTH = 0, SOUTH = 1, EAST = 2, WEST = 3 } direction_t;
int f_dir(direction_t d) { return (int)d + NORTH; }
int g_dir(int n) { return n + SOUTH + EAST + WEST; }
