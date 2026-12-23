"""Prepare the V66 reference and the original packet stream for the translator."""

import hashlib
import subprocess
import struct
import sys
from pathlib import Path


def verify(path, digest):
    b = path.read_bytes()
    if hashlib.sha256(b).hexdigest() != digest:
        raise ValueError(f"Unexpected input: {path}")
    return b


base = Path(sys.argv[1]).resolve()
for i, h in {
    19: "4b4e83801bf0e1b6861039771146c022d1520cc530394ea620ad01592773ee4a",
    20: "3b9ae7b52f21f188ea600cbf5dce977abd8bfc47b816691c7ebd8e2672cad102",
    21: "7412cb75f15c2948c676418bb125a648ee0665a48c501e30e026088151873c21",
    24: "a5a0d2970e1a7f885e0ddef68ad8dcdbc87413ced1b58dc11ee7dda70cb8cd94",
}.items():
    dest = Path(f"adsp2.b{i}")
    b = verify(base / dest, h)
    dest.write_bytes(b)

code = Path("adsp2.b19").read_bytes()
hdr = bytearray(192)
struct.pack_into(
    "<16sHH5I6H",
    hdr,
    0,
    b"\x7fELF\1\1\1",
    2,
    164,
    1,
    0,
    0,
    52,
    0x66,
    52,
    0,
    0,
    40,
    3,
    2,
)
struct.pack_into("<10I", hdr, 92, 1, 1, 6, 0xB0100000, 192, len(code), 0, 0, 4, 0)
struct.pack_into("<10I", hdr, 132, 7, 3, 0, 0, 172, 17, 0, 0, 1, 0)
hdr[172:189] = b"\0.text\0.shstrtab\0"
Path("donor.elf").write_bytes(hdr + code)
with open("core", "w") as f:
    for start, end in [(0xB0657CA0, 0xB065E540), (0xB01A9F80, 0xB01AA12C)]:
        lines = subprocess.check_output(
            [
                "llvm-objdump",
                "-d",
                "--no-show-raw-insn",
                f"--start-address={start}",
                f"--stop-address={end}",
                "donor.elf",
            ],
            text=True,
        ).splitlines()
        items = [line for line in lines if line.startswith("b0") and line[8:9] == ":"]
        assert len(items) * 4 == end - start
        for line in items:
            print(line, file=f)
