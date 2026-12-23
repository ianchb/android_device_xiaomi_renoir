import re, struct

d = "adsp2.b"


def blob(n, start, end):
    print(f'.incbin "{d}{n}",{start},{end - start}')


print(".text")
for a, b in [(0x49160, 0x49700), (0x4A320, 0x4B180), (0x1DF9E0, 0x1DFC10)]:
    print(f"B{a:x}:")
    blob(
        24 if a < 0x100000 else 19,
        a - (0x16000 if a < 0x100000 else 0x100000),
        b - (0x16000 if a < 0x100000 else 0x100000),
    )
for a in [
    0x49160,
    0x49560,
    0x4A320,
    0x4A400,
    0x4A4E0,
    0x4A570,
    0x4AB20,
    0x4AE60,
    0x1DF9E0,
    0x1DFA84,
]:
    b = 0x49160 if a < 0x4A320 else 0x4A320 if a < 0x100000 else 0x1DF9E0
    print(f"Lb0{a:06x} = B{b:x}+{a - b}")
print("Lb01effa8: { jumpr r31 }")
for a, b in zip(
    "7ca0 7ec0 8680 8c80 8260 8e20 7e00".split(),
    "setup create init flen rate encode destroy".split(),
):
    print(f".global {b}\n.hidden {b}\n{b} = Lb065{a}")
print('.section .data,"aw"\n.p2align 4\nG: .space 32\n.text\n.p2align 4\nC:')
blob(21, 0, 0x500)
print(".data\nT:")
blob(20, 0x66F98, 0x66FC0)
print(".data\n.p2align 4\nD:")
data = open(d + "19", "rb").read()
start = 0x825700
for i in range(0x826100, 0x826E48, 4):
    v = struct.unpack_from("<I", data, i)[0]
    if 0xB0920000 < v < 0xB0930000:
        blob(19, start, i)
        print(".word D+" + str(v - 0xB0925700))
        start = i + 4
blob(19, start, 0x826E48)
print(".text")


def pc(r, v):
    print("{ " + r + " = add(pc,##" + v + "@PCREL) }")


def sub(m):
    v = int(m[1], 0) & 0xFFFFFFFF
    if 0xB0925700 <= v < 0xB092DF00:
        return "D+" + str(v - 0xB0925700)
    if 0xB0C5BF98 <= v < 0xB0C5BFC0:
        return "T+" + str(v - 0xB0C5BF98)
    if v == 0xB18DE014:
        return "G+20"
    return m[0]


for line in open("core"):
    a = line[:8]
    s = line[10:].strip()
    if "{" in s:
        p = []
        print("L" + a + ":")
    if "immext(" in s:
        continue
    s = s.replace("{", "").strip()
    s = re.sub(r"##(-?0x[0-9a-f]+)", sub, s)
    s = re.sub(r"(?<!#)0x(b0[0-9a-f]{6})", r"L\1", s)
    if "gp+" in s:
        off = int(re.search("gp.#[^)]*", s)[0][4:], 0)
        r = (
            "r8"
            if s.startswith("memw")
            else "r" + s.split()[0].split(":")[-1].strip("r")
        )
        if a == "b065aeb0":
            r = "r3"
        if a == "b065add8":
            r = "r23"
        pc(r, ("G" if off < 32 else "C") + "+" + str(off))
        s = re.sub(r"gp.#[^)]*", r + "+#0", s)
    if m := re.search(r"([GDT]\+\d+)", s):
        v = m[1]
        if v[0] == "D" and (int(v[2:]) < 0xA00 or int(v[2:]) > 0x2000):
            s = s.replace(v, "#0")
        elif " = memw(" in s and s.index(" = memw(") < s.index(v):
            r = s.split(" = memw(")[0].split()[-1]
            r = "r0" if a == "b065c2b8" else r
            pc(r, v)
            s = re.sub(
                r"memw\((r\d+<<#0x2\+)?[GDT]\+\d+\)",
                lambda x: "memw(" + r + "+" + (x[1][:-1] if x[1] else "#0") + ")",
                s,
            )
        elif "asl(" in s:
            r = "r5" if "r28" in s else "r11"
            pc(r, v)
            s = s.replace(v, r)
            s = re.sub(
                r"add[(](r[0-9]+),asl[(](r[0-9]+),#0x3[)][)]", r"addasl(\1,\2,#3)", s
            )
        elif "if (" in s:
            pc("r7", v)
            s = s.replace(v, "r7")
        elif s.startswith("memw") or "combine(" in s:
            s = s.replace(v, "#0")
        else:
            s = s.replace(v, "add(pc,##" + v + "@PCREL)")
    p.append(s)
    if "}" in s:
        print("{ " + "; ".join(p))
for name, addr in [("mul", "ae60"), ("div", "ab20")]:
    print(
        f".global __hexagon_{name}df3\n.hidden __hexagon_{name}df3\n.set __hexagon_{name}df3,Lb004{addr}"
    )
