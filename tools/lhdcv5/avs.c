// Shima AVS CAPI v2 bridge for stereo LHDC V5 encoding.
typedef unsigned u32;
typedef unsigned char byte;
typedef struct {
  void *data;
  u32 len, cap;
} Buffer;
typedef struct {
  byte valid, input;
  unsigned short pad;
  u32 index;
} Port;
typedef struct {
  u32 id;
  Buffer payload;
  Port port;
} Prop;
typedef struct {
  u32 count;
  Prop *items;
} Props;
typedef struct {
  u32 flags, reserved;
  long long timestamp;
  Buffer *buf;
  u32 count;
} Stream;
typedef struct {
  Port port;
  Buffer payload;
} Event;
typedef struct {
  u32 param_id, token;
  Buffer payload;
} ServiceEvent;
typedef int (*Notify)(void *, u32, Event *);
typedef struct {
  Notify notify;
  void *ctx;
} Callback;
typedef struct Encoder Encoder;
typedef struct {
  int (*process)(Encoder *, Stream **, Stream **);
  int (*end)(Encoder *);
  int (*set)(Encoder *, u32, Port *, Buffer *);
  int (*get)(Encoder *, u32, Port *, Buffer *);
  int (*set_props)(Encoder *, Props *);
  int (*get_props)(Encoder *, Props *);
} Methods;
struct Encoder {
  const Methods *ops;
  Callback cb;
  void *h;
  u32 fs, bits, q, layout, seq, mtu, limit, floor;
  int samples;
  u32 pending_samples, packet_size, frame_flags;
  long long frame_timestamp;
  int planar[1920];
  byte frame[4096];
};
_Static_assert(sizeof(Prop) == 24 && sizeof(ServiceEvent) == 20 &&
                   __builtin_offsetof(Stream, buf) == 16,
               "AVS ABI");
enum { Error = 1, Bad = 2, Unsupported = 4, Short = 16 };
enum { LhdcV5AmdbId = 0x1000b405 };
enum { Interleaved, Packed, Unpacked };
enum { TimestampValid = 1 };
enum {
  EventKpps = 0,
  EventPortThreshold = 8,
  EventDataToService = 10,
  ShimaCopFrameLength = 0x132e6,
};
extern void setup(void *);
extern int create(int, void **), init(void *, int, int, int, int, int, int),
    flen(void *, int *), rate(void *, int),
    encode(void *, void *, int, void *, int, int *, int *), destroy(void *);
extern void *qurt_elite_memory_malloc(u32, u32);
extern void qurt_elite_memory_free(void *);
// The donor keeps its 1 KiB workspace across sessions. Give it module lifetime.
static byte workspace[1024] __attribute__((aligned(128)));
static int setting_up;
static void *allocate(u32 n) {
  if (setting_up && n == sizeof(workspace))
    return workspace;
  return qurt_elite_memory_malloc(n, 0);
}
static void release(void *p) {
  if (p && p != workspace)
    qurt_elite_memory_free(p);
}
static struct {
  void *(*alloc)(u32);
  void (*release)(void *);
} callbacks = {allocate, release};
static Encoder *owner;
static int notify(Encoder *s, u32 event, int input, void *data, u32 bytes) {
  if (!s->cb.notify)
    return 0;
  Event e = {{input >= 0, input == 1, 0, 0}, {data, bytes, bytes}};
  return s->cb.notify(s->cb.ctx, event, &e);
}
static u32 threshold(Encoder *s) {
  return s->samples * (s->bits >> 3) * (s->layout == Unpacked ? 1 : 2);
}
static int end(Encoder *s) {
  if (s->h)
    destroy(s->h);
  s->h = 0;
  if (owner == s)
    owner = 0;
  return 0;
}
static int quality(u32 b) {
  return b >= 900000   ? 7
         : b >= 500000 ? 6
         : b >= 400000 ? 5
         : b >= 320000 ? 4
         : b >= 256000 ? 3
                       : -1;
}
static int set(Encoder *s, u32 id, Port *p, Buffer *b) {
  if (!b || !b->data || b->len > b->cap)
    return Bad;
  u32 *v = b->data;
  if (id == 0x10c13) {
    if (b->len < 4 || !s->h || quality(*v) < 0)
      return Bad;
    u32 target = *v > s->limit ? s->limit : *v;
    if (target < s->floor)
      target = s->floor;
    return rate(s->h, quality(target)) ? Error : 0;
  }
  if (id != 0x12f2f)
    return Unsupported;
  if (b->len < 64 || v[5] != 5 || (v[1] & 65535) != 2 ||
      (s->fs && v[0] != s->fs) || v[9] || v[13] ||
      (s->bits != 16 && s->bits != 32))
    return Bad;
  u32 sample_rate = v[0];
  if (sample_rate != 44100 && sample_rate != 48000 &&
      sample_rate != 96000 && sample_rate != 192000)
    return Bad;
  if (owner && owner != s)
    return Error;
  u32 mtu = v[10] >> 16;
  u32 target = v[8];

  // Shima places mbr_enabled after llac_enabled in the LHDC config.
  u32 floor = v[14] ? 320000 : 0;
  u32 limit = v[6] && !floor && v[7] > 256000 ? 256000 : v[7];
  if (floor > limit)
    return Bad;
  if ((v[6] && floor) || target < floor)
    target = floor;
  if (target > limit)
    target = limit;
  int index = quality(target);
  if (index < 0 || mtu < 620)
    return Bad;
  end(s);
  owner = s;
  setting_up = 1;
  setup(&callbacks);
  setting_up = 0;
  s->fs = sample_rate;
  s->mtu = mtu;
  s->limit = limit;
  s->floor = floor;
  s->seq = 0;
  s->pending_samples = 0;
  s->packet_size = 0;
  if (create(1, &s->h) || !s->h ||
      init(s->h, s->fs, s->bits == 16 ? 16 : 24, 9, 50, 600, 20) ||
      flen(s->h, &s->samples) || s->samples <= 0 || s->samples > 960 ||
      rate(s->h, index)) {
    end(s);
    return Error;
  }
  u32 bytes = threshold(s);
  u32 samples_per_channel = s->samples;
  // The service otherwise sizes each CoP packet from the PCM consumed
  // in the call that produced it. With 1 ms AFE input buffers this is
  // only the last fifth of the 5 ms LHDC frame.
  ServiceEvent frame_length = {
      ShimaCopFrameLength, 0,
      {&samples_per_channel, sizeof(samples_per_channel), sizeof(samples_per_channel)}};
  if (notify(s, EventDataToService, -1, &frame_length, sizeof(frame_length)) ||
      notify(s, EventPortThreshold, 1, &bytes, sizeof(bytes)) ||
      notify(s, EventPortThreshold, 0, &s->mtu, sizeof(s->mtu))) {
    end(s);
    return Error;
  }
  return 0;
}
static int process(Encoder *s, Stream **in, Stream **out) {
  if (!out || !*out || !(*out)->buf || (*out)->count != 1)
    return Bad;
  Buffer *output = (*out)->buf;
  output->len = 0;
  u32 buffers = s->layout == Unpacked ? 2 : 1;
  if (!s->h || !in || !*in || !(*in)->buf || (*in)->count != buffers)
    return Bad;

  Buffer *input = (*in)->buf;
  u32 input_bytes = input[0].len;
  u32 sample_bytes = s->bits >> 3;
  u32 stride = sample_bytes * (buffers == 1 ? 2 : 1);
  u32 samples = input_bytes >> (s->bits == 16 ? 1 : 2);
  if (buffers == 1)
    samples >>= 1;
  for (u32 i = 0; i < buffers; i++) {
    u32 bytes = input[i].len;
    input[i].len = 0;
    if (bytes != input_bytes || bytes > input[i].cap || (bytes && !input[i].data))
      return Bad;
  }
  if (input_bytes & (stride - 1))
    return Bad;

  if (!s->packet_size) {
    u32 remaining = s->samples - s->pending_samples;
    u32 take = samples < remaining ? samples : remaining;
    if (!s->pending_samples && take) {
      s->frame_flags = (*in)->flags & TimestampValid;
      s->frame_timestamp = (*in)->timestamp;
    }
    for (u32 channel = 0; channel < 2; channel++) {
      const void *src = input[buffers == 2 ? channel : 0].data;
      int *dest = s->planar + channel * s->samples + s->pending_samples;
      for (u32 i = 0; i < take; i++) {
        u32 pos = i;
        if (s->layout == Interleaved)
          pos = 2 * i + channel;
        else if (s->layout == Packed)
          pos += channel * samples;
        dest[i] = s->bits == 16 ? ((const short *)src)[pos]
                               : ((const int *)src)[pos] >> (s->q - 23);
      }
    }
    for (u32 i = 0; i < buffers; i++)
      input[i].len = take * stride;
    s->pending_samples += take;
    if (s->pending_samples < (u32)s->samples)
      return 0;

    int bytes = 0, frames = 0;
    s->pending_samples = 0;
    if (encode(s->h, s->planar, s->samples, s->frame, sizeof(s->frame),
               &bytes, &frames) ||
        frames != 1 || bytes <= 0 || (u32)bytes > sizeof(s->frame) ||
        (u32)bytes + 2 > s->mtu)
      return Error;
    s->packet_size = bytes + 2;
  }

  if (!output->data || output->cap < s->packet_size)
    return Short;
  byte *packet = output->data;
  packet[0] = (1 << 2) | 1;
  packet[1] = s->seq++;
  for (u32 i = 2; i < s->packet_size; i++)
    packet[i] = s->frame[i - 2];
  output->len = s->packet_size;
  (*out)->flags = s->frame_flags;
  (*out)->timestamp = s->frame_timestamp;
  s->packet_size = 0;
  return 0;
}
static int get(Encoder *s, u32 id, Port *p, Buffer *b) { return Unsupported; }
static int set_props(Encoder *s, Props *list) {
  if (!list || (!list->items && list->count))
    return Bad;
  int rc = 0;
  for (u32 i = 0; i < list->count; i++) {
    Prop *p = list->items + i;
    u32 *v = p->payload.data;
    if (p->payload.len > p->payload.cap || (p->payload.len && !v))
      return Bad;
    switch (p->id) {
    case 0x10001:
      if (p->payload.len < 8)
        return Short;
      s->cb = *(Callback *)v;
      break;
    case 0x10002:
    case 0x10003:
    case 0x10005:
      break;
    case 0x10004:
    case 0x10008:
      if (p->payload.len < (p->id == 0x10008 ? 36 : 32) || v[0])
        return Bad;
      if (p->id == 0x10008)
        v++;
      // Shima can pass an incomplete media format before configuring the port.
      u32 storage_bits = v[3] == 24 ? 32 : v[3];
      if (!s->fs && v[2] == (u32)-1 && v[5] == (u32)-1) {
        if (storage_bits != 16 && storage_bits != 32)
          return Bad;
        s->bits = storage_bits;
        s->q = storage_bits - 1;
        s->layout = Interleaved;
        break;
      }
      if (v[2] != 2 || (v[3] != 16 && v[3] != 24 && v[3] != 32) || v[7] > Unpacked ||
          (storage_bits == 32 && (v[4] < 23 || v[4] > 31)))
        return Bad;
      if (v[5] != 44100 && v[5] != 48000 && v[5] != 96000 && v[5] != 192000)
        return Bad;
      if (s->h && (s->fs != v[5] || s->bits != storage_bits))
        return Bad;
      s->fs = v[5];
      s->bits = storage_bits;
      s->q = v[4];
      s->layout = v[7];
      break;
    case 0x20001:
      s->seq = 0;
      s->pending_samples = 0;
      s->packet_size = 0;
      break;
    default:
      rc |= Unsupported;
    }
  }
  return rc;
}
static int get_props(Encoder *s, Props *list) {
  if (!list || (!list->items && list->count))
    return Bad;
  int rc = 0;
  for (u32 i = 0; i < list->count; i++) {
    Prop *p = list->items + i;
    Buffer *b = &p->payload;
    u32 *v = b->data;
    b->len = 0;
    if (!v)
      return Bad;
    if (p->id == 3 || p->id == 4) {
      if (b->cap < 1)
        return Short;
      *(byte *)v = p->id == 4;
      b->len = 1;
      continue;
    }
    if (b->cap < 4)
      return Short;
    switch (p->id) {
    case 0:
      *v = sizeof(Encoder);
      break;
    case 1:
      *v = 16384;
      break;
    case 2:
      if (b->cap < 8)
        return Short;
      v[1] = 0;
      b->len = 8;
      continue;
    case 0x30002:
      *v = s && s->h ? (p->port.input ? threshold(s) : s->mtu) : 2048;
      break;
    case 0x30003:
      *v = 4;
      break;
    case 0x40001:
    case 0x40003:
      if (b->cap < 8)
        return Short;
      v[0] = 2;
      v[1] = LhdcV5AmdbId;
      b->len = 8;
      continue;
    default:
      rc |= Unsupported;
      continue;
    }
    b->len = 4;
  }
  return rc;
}
static const Methods ops = {process, end, set, get, set_props, get_props};
#define API __attribute__((visibility("default")))
API int capi_v2_lhdcv5_enc_get_static_properties(Props *unused, Props *props) {
  return props ? get_props(0, props) : 0;
}
API int capi_v2_lhdcv5_enc_init(Encoder *s, Props *props) {
  if (!s || s == owner)
    return Bad;
  s->h = 0;
  s->ops = &ops;
  s->fs = 0;
  s->bits = 0;
  s->cb.notify = 0;
  s->cb.ctx = 0;
  s->pending_samples = 0;
  s->packet_size = 0;
  int rc = set_props(s, props);
  if (rc & ~Unsupported)
    return rc;
  u32 kpps = 40000;
  notify(s, EventKpps, -1, &kpps, sizeof(kpps));
  return 0;
}
API const unsigned short shared_lib_build_property[] = {2, 1, 1, 1, 0,
                                                        0, 0, 0, 0, 0};
