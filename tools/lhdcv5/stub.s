.text
.global _start
_start:
{ r0=##0xb18de000 }
{ gp=r0 }
{ jump run }
.global setup
setup:
{ r8=##0xb0657ca0 }
{ jumpr r8 }
.global create
create:
{ r8=##0xb0657ec0 }
{ jumpr r8 }
.global init
init:
{ r8=##0xb0658680 }
{ jumpr r8 }
.global flen
flen:
{ r8=##0xb0658c80 }
{ jumpr r8 }
.global rate
rate:
{ r8=##0xb0658260 }
{ jumpr r8 }
.global encode
encode:
{ r8=##0xb0658e20 }
{ jumpr r8 }
