#!/bin/bash
set -euo pipefail
ulimit -c 0
src=$(realpath "$(dirname "$0")")
donor=$(realpath "$1")
output=$(realpath -m "$2")
build=$(mktemp -d)
trap 'rm -rf -- "$build"' EXIT
cd "$build"
cp "$src"/{gen.py,prepare.py,trig.c,avs.c,stub.s,matrix.c,avstest.c,link} .
mkdir donor
for i in 19 20 21 24; do
  mcopy -i "$donor" "::image/adsp2.b$i" "donor/adsp2.b$i"
done
donor=$build/donor
python3 prepare.py "$donor"
cat > fw.s <<END
.section .rt,"ax"
.incbin "adsp2.b24"
.section .fw,"ax"
.incbin "adsp2.b19",0,0xeffa8
{ jumpr r31 }
.incbin "adsp2.b19",0xeffac
.section .datafw,"aw"
.incbin "adsp2.b20"
.section .sdatafw,"aw"
.incbin "adsp2.b21"
END
clang -target hexagon -mcpu=hexagonv66 -G0 -c stub.s fw.s
python3 gen.py >pic.s
sed -Ei "s/^([a-zA-Z0-9]+) = (.*)/.set \1, \2/;s/([GCDT])(\+[0-9]+)@PCREL/\1@PCREL\2/g" pic.s
clang -target hexagon -mcpu=hexagonv66 -G0 -c pic.s
clang -target hexagon -mcpu=hexagonv66 -G0 -O2 -fPIC -ffreestanding -c trig.c
clang -target hexagon -mcpu=hexagonv66 -O2 -G0 -ffreestanding -fPIC -fvisibility=hidden -c avs.c
encoder=capi_v2_lhdcv5_enc.so
# The Shima loader expects executable and writable load segments on separate pages.
ld.lld -shared --no-rosegment --hash-style=sysv -z separate-code -z norelro \
    -z max-page-size=4096 -soname capi_v2_lhdcv5_enc.so \
    -o "$encoder" avs.o pic.o trig.o
llvm-readelf --dyn-syms "$encoder"
llvm-strip -s "$encoder"
for fs in 44100 96000 192000 48000;do for bits in 16 24;do for q in 3 4 6 7 5;do
clang -target hexagon -mcpu=hexagonv66 -G0 -O2 -ffreestanding -c matrix.c -DFS=$fs -DBITS=$bits -DQ=$q
ld.lld -T link stub.o matrix.o fw.o -o test
ld.lld -Ttext=0x4320000 -e run matrix.o pic.o trig.o -o isolate
timeout 3 qemu-hexagon-static -cpu v67 test >a
timeout 3 qemu-hexagon-static -cpu v67 isolate >b
cmp a b
python3 - <<'PY'
import struct
data=open("b","rb").read()
pos=0
for j in range(32):
    create,heap,init,flen,n,rate,encode,size,count=struct.unpack_from("<9I",data,pos)
    assert not (create|init|flen|rate|encode) and n in (240,480,960) and count==1 and 0<size<=4096
    pos+=36+size
assert pos+40==len(data)
PY
echo "$fs $bits $q $(wc -c <a)"
done;done;done
clang -target hexagon -mcpu=hexagonv66 -G0 -O2 -ffreestanding -c avstest.c
ld.lld -Ttext=0x7230000 -e run avstest.o pic.o trig.o -o avstest
timeout 4 qemu-hexagon-static -cpu v67 avstest >packets
python3 - <<'PY'
a=open('a','rb').read()
b=open('packets','rb').read()
assert len(a)==9256 and len(b)==16256
for i in range(64):
 j=i%32
 assert b[i*254+2:i*254+254]==a[j*288+36:j*288+288],i
print('AVS packets OK')
PY
install -Dm644 "$encoder" "$output"
