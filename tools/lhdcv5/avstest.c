#include "avs.c"
static byte heap[524288] __attribute__((aligned(128)));
static u32 used;
void *qurt_elite_memory_malloc(u32 n, u32 flags) {
  if (n > sizeof(heap) - used)
    return 0;
  void *p = heap + used;
  used += (n + 127) & ~127;
  return p;
}
void qurt_elite_memory_free(void *p) {}
static int seen;
static int observe(void *ctx, u32 event, Event *info) {
  if (event == EventKpps)
    return 0;
  if (event == EventDataToService) {
    const ServiceEvent *data = info->payload.data;
    if (info->port.valid || info->payload.len != sizeof(*data) ||
        data->param_id != ShimaCopFrameLength || data->token ||
        data->payload.len != sizeof(u32) || *(const u32 *)data->payload.data != 240)
      return 1;
    seen |= 4;
    return 0;
  }
  if (event != EventPortThreshold || !info->port.valid || info->payload.len != 4)
    return 1;
  if (*(u32 *)info->payload.data != (info->port.input ? 1920 : 663))
    return 1;
  seen |= 1 << info->port.input;
  return 0;
}
static Encoder s;
static int pcm[2 * 960];
static byte out[679];
static void send(void *p, u32 n) {
  asm volatile("r0=#1\nr1=%0\nr2=%1\nr6=#64\ntrap0(#1)" ::"r"(p), "r"(n)
               : "r0", "r1", "r2", "r6", "memory");
}
#define CHECK(x)                                                               \
  do {                                                                         \
    if (!(x))                                                                  \
      return __LINE__;                                                         \
  } while (0)
int test(void) {
  static u32 cfg[16] = {48000,  2, 0x201,          0, 44, 5, 0, 900000,
                        400000, 0, (663 << 16) | 1};
  Buffer config = {cfg, 64, 64};
  static u32 fmt[] = {0, 0, 2, 32, 31, 48000, 1, 0};
  Callback cb = {observe, 0};
  Prop prop[] = {{0x10004, {fmt, 32, 32}}, {0x10001, {&cb, 8, 8}}};
  Props list = {2, prop};
  u32 size = 0;
  Prop req = {0, {&size, 0, 4}};
  Props ask = {1, &req};
  CHECK(!capi_v2_lhdcv5_enc_get_static_properties(0, &ask) &&
        size == sizeof(s));
  byte boolean = 0;
  Prop need_buffering = {4, {&boolean, 0, 1}};
  Props buffering = {1, &need_buffering};
  CHECK(!get_props(0, &buffering) && boolean && need_buffering.payload.len == 1);
  u32 media[2] = {0, 0};
  Prop format = {0x40001, {media, 0, sizeof(media)}, {1, 0, 0, 0}};
  Props format_query = {1, &format};
  CHECK(!get_props(0, &format_query) && media[0] == 2 &&
        media[1] == LhdcV5AmdbId && format.payload.len == sizeof(media));
  Buffer inbuf = {pcm, 1920, 1920}, outbuf = {out, 0, sizeof(out)};
  Stream i = {.buf = &inbuf, .count = 1}, o = {.buf = &outbuf, .count = 1},
         *in = &i, *output = &o;
  for (int k = 0; k < 2; k++) {
    if (k)
      fmt[2] = fmt[5] = (u32)-1;
    CHECK(!capi_v2_lhdcv5_enc_init(&s, &list));
    cfg[5] = 4;
    CHECK(s.ops->set(&s, 0x12f2f, 0, &config) == Bad);
    cfg[5] = 5;
    CHECK(!s.ops->set(&s, 0x12f2f, 0, &config));
    CHECK(s.fs == 48000 && s.samples == 240 && seen == 7);
    if (k) {
      fmt[2] = 2;
      fmt[5] = 48000;
      CHECK(!s.ops->set_props(&s, &list));
    }
    seen = 0;
    inbuf.len = 1;
    CHECK(s.ops->process(&s, &in, &output) == Bad);
    for (int j = 0; j < 32; j++) {
      for (int n = 0; n < 480; n++)
        pcm[(n % 240) * 2 + n / 240] =
            (u32)(((int)((n * 73891u + j * 87661u) * 16777619u)) >> 10) << 8;
      outbuf.cap = k ? 384 : sizeof(out);
      for (int part = 0; part < (k ? 5 : 1); ++part) {
        inbuf.data = pcm + 96 * part;
        inbuf.len = k ? 384 : 1920;
        i.timestamp = 5000 * j + 1000 * part;
        i.flags = TimestampValid;
        CHECK(!s.ops->process(&s, &in, &output));
        CHECK(inbuf.len == (k ? 384 : 1920));
        if (k && part < 4)
          CHECK(!outbuf.len);
      }
      CHECK(outbuf.len == 254 && out[0] == 5 && out[1] == j);
      CHECK(o.flags == TimestampValid && o.timestamp == 5000 * j);
      send(out, 254);
    }
    inbuf.data = pcm;
    outbuf.cap = sizeof(out);
    // Exercise the AVS bitrate parameter without resetting the stream.
    u32 rates[] = {256000, 400000, 500000, 900000, 400000};
    u32 previous = outbuf.len;
    for (int j = 0; j < 5; ++j) {
      Buffer change = {&rates[j], 4, 4};
      CHECK(!s.ops->set(&s, 0x10c13, 0, &change));
      inbuf.len = 1920;
      CHECK(!s.ops->process(&s, &in, &output));
      CHECK(out[1] == 32 + j);
      CHECK((j == 0 || j == 4) ? outbuf.len < previous : outbuf.len > previous);
      previous = outbuf.len;
    }
    CHECK(outbuf.len == 254);
    u32 excessive = 1000000;
    Buffer request = {&excessive, 4, 4};
    CHECK(!s.ops->set(&s, 0x10c13, 0, &request));
    inbuf.len = 1920;
    CHECK(!s.ops->process(&s, &in, &output));
    CHECK(outbuf.len > previous);
    cfg[6] = 1;
    cfg[14] = k;
    CHECK(!s.ops->set(&s, 0x12f2f, 0, &config));
    inbuf.len = 1920;
    CHECK(!s.ops->process(&s, &in, &output));
    u32 start = outbuf.len;
    CHECK(start < 254);
    excessive = 256000;
    CHECK(!s.ops->set(&s, 0x10c13, 0, &request));
    inbuf.len = 1920;
    CHECK(!s.ops->process(&s, &in, &output));
    CHECK(outbuf.len == start);
    excessive = 400000;
    CHECK(!s.ops->set(&s, 0x10c13, 0, &request));
    inbuf.len = 1920;
    CHECK(!s.ops->process(&s, &in, &output));
    CHECK(outbuf.len == (k ? 254 : start));
    cfg[6] = cfg[14] = 0;
    CHECK(!s.ops->end(&s));
    used = 0;  // Reset the bump allocator after the session releases its buffers.
  }
  return 0;
}
void run(void) {
  int code = test();
  asm volatile("r0=%0\nr6=#93\ntrap0(#1)" ::"r"(code) : "r0", "r6", "memory");
}
