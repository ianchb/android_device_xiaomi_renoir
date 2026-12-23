typedef unsigned U;
static char heap[1024 * 1024] __attribute__((aligned(128)));
static U used;
void *alloc(U n) {
  void *p = heap + used;
  used += (n + 127) & ~127;
  return used <= sizeof(heap) ? p : 0;
}
void release(void *p) {}
void *cb[] = {alloc, release};
extern void setup(void *);
extern int create(int, void **), init(void *, int, int, int, int, int, int),
    flen(void *, int *), rate(void *, int),
    encode(void *, void *, int, void *, int, int *, int *);
static int pcm[4096], res[32];
static unsigned char out[4096];
void writebuf(void *p, U n) {
  asm volatile("r0=#1\nr1=%0\nr2=%1\nr6=#64\ntrap0(#1)" ::"r"(p), "r"(n)
               : "r0", "r1", "r2", "r6", "memory");
}
void run() {
  void *h = 0;
  setup(cb);
  res[0] = create(1, &h);
  res[1] = used;
  if (h) {
    res[2] = init(h, FS, BITS, 9, 50, 600, 20);
    res[3] = flen(h, res + 4);
    res[5] = rate(h, Q);
    if (!res[2] && res[4] > 0 && res[4] <= 2048) {
      for (int j = 0; j < 32; j++) {
        for (int i = 0; i < 4096; i++)
          pcm[i] = ((int)((i * 73891u + j * 87661u) * 16777619u)) >> 10;
        res[6] = encode(h, pcm, res[4], out, 4096, res + 7, res + 8);
        writebuf(res, 36);
        if (res[7] > 0 && res[7] <= 4096)
          writebuf(out, res[7]);
      }
    }
  }
  writebuf(res, 40);
  asm volatile("r0=#0\nr6=#93\ntrap0(#1)");
}
