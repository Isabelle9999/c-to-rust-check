int f_void(void) { return 0; }
int g_empty() { return 1; }
void g_void(int *p) { *p = 1; }
void g_early(int *p) { if (*p) return; *p = 2; }
void *g_vptr(void *p) { return p; }
const void *g_cvptr(const void *p) { (void)p; return p; }
int g_cast(void *p) { int *q = p; return *q + (p != (void *)0); }
