// SPDX-License-Identifier: Apache-2.0
// Carry the sub-tick remainder into the second CIS offset check.
.syntax unified
.cpu cortex-m0
.thumb
.text
.balign 4
.org 0x24
    mov r7,r0
    ldr r1, tick
    lsls r0,r0,#1
    adds r0,r0,r1
    subs r0,#1
    bl divide
    ldr r1,tick
    muls r1,r0
    lsrs r1,r1,#1
    subs r7,r7,r1
    str r7,[sp,#20]  // signed offset lost to 312.5 us clock rounding
    movs r1,#0x87
    lsls r1,r1,#2
    ldr r2,[r4]
    ldrh r1,[r2,r1]
    str r1,[sp,#24]
    lsls r1,r1,#2
    adds r7,r1,r5
    ldr r2,[sp,#32]
    adds r5,r0,r2
    ldr r0,mask
    mov r4,r5
    ands r4,r0
    movs r3,#1
    lsls r3,r3,#27
    subs r2,r5,r7
    ands r2,r0
    cmp r2,r3
    bls resume
    ldr r2,[sp,#28]
    ldrh r2,[r2,#6]
    lsls r2,r2,#2
next:
    adds r5,r2,r4
    mov r4,r5
    ands r4,r0
    subs r5,r5,r7
    ands r5,r0
    cmp r5,r3
    bhi next
    mov r5,r4
.org 0x76
resume:
.org 0xec
    ands r2,r0
    ldr r0,tick
    muls r2,r0
    lsrs r2,r2,#1
    ldr r0,[sp,#20]
    adds r0,r2
    str r0,[sp,#32]
    lsrs r0,r0,#2
    cmp r0,#125
    blo retry
    str r4,[sp,#24]
    ldr r4,[sp,#12]
    ldr r2,[r4,#4]
    ldrb r0,[r4]
    subs r0,#1
    muls r2,r0
    ldr r0,[r4,#8]
    adds r2,r0
    ldr r0,[sp,#4]
    adds r2,r0
    ldr r0,[sp,#8]
    subs r0,r0,r2
    ldr r2,[sp,#16]
    ldr r4,[sp,#32]
    adds r2,r4
    ldr r4,[sp,#24]
    cmp r2,r0
    blo accept
    b retry
    nop
.org 0x128
retry:
.org 0x136
accept:
.org 0x170
tick: .word 625
mask: .word 0xfffffff
