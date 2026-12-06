"""Regenerate composition samples in the effect loader's signed 8-bit format."""

import math
import struct
from pathlib import Path

SAMPLE_RATE = 24000
RESONANCE_HZ = 203
OUTPUT = Path(__file__).resolve().parent

# Time in milliseconds and normalized drive envelope, with zero at both ends.
# Use the board's nominal resonance and leave amplitude headroom for composition.
PATTERNS = {
    3: (RESONANCE_HZ, 60, ((0, 0), (6, .25), (19, .45), (30, .19),
                           (43, .39), (54, .19), (60, 0))),
    4: (RESONANCE_HZ, 25, ((0, 0), (5, .12), (18, .62), (25, 0))),
    5: (RESONANCE_HZ, 60, ((0, 0), (12, .08), (48, .57), (60, 0))),
    6: (RESONANCE_HZ, 25, ((0, 0), (5, .62), (17, .22), (25, 0))),
    7: (RESONANCE_HZ, 15, ((0, 0), (4, .48), (9, .30), (15, 0))),
    8: (195, 20, ((0, 0), (5, .33), (12, .25), (20, 0))),
}


def render(frequency, duration_ms, points):
    samples = []
    for index in range(duration_ms * SAMPLE_RATE // 1000):
        time_ms = index * 1000 / SAMPLE_RATE
        start, end = next((a, b) for a, b in zip(points, points[1:]) if time_ms < b[0])
        fraction = (time_ms - start[0]) / (end[0] - start[0])
        envelope = start[1] + fraction * (end[1] - start[1])
        value = round(127 * envelope * math.sin(math.tau * frequency * index / SAMPLE_RATE))
        samples.append(value)
    return struct.pack(f"<{len(samples)}b", *samples)


if __name__ == "__main__":
    (OUTPUT / "primitive_effect_0.bin").write_bytes(bytes(24))
    for effect_id, pattern in PATTERNS.items():
        (OUTPUT / f"primitive_effect_{effect_id}.bin").write_bytes(render(*pattern))
