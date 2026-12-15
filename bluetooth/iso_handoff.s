// SPDX-License-Identifier: Apache-2.0
// Detach complete ISO SDUs before returning their HCI buffers.
.syntax unified
.cpu cortex-m0
.thumb
.text
.balign 4
// Original frame: sp+20 is stream, sp+36 is input queue, r4 last packet.
// The six low stack slots hold count, vector, copied source, payload,
// saved SDU length, and stream. The caller already checked the SDU limit.
.org 2
    uxtb r0,r3
    str r0,[sp]
    lsls r0,r0,#2
    ldr r1,vector_alloc
    ldr r1,[r1]
    blx r1
    cmp r0,#0
    beq done
    str r0,[sp,#4]
    movs r5,#0
    str r5,[sp,#8]
    ldr r7,[sp,#24]
next_packet:
    cmp r7,#0
    beq rollback
    ldr r1,payload
    ldr r1,[r1]
    mov r0,r7
    blx r1
    str r0,[sp,#12]
    ldr r1,[sp,#20]
    ldr r1,[r1,#16]
    adds r1,#46
    mov r0,r7
    bl seq
    ldrh r2,[r7,#2]
    lsls r2,r2,#18
    lsrs r2,r2,#18
    adds r0,r7,#4
    adds r0,r0,r2
    ldr r3,[sp,#12]
    subs r2,r0,r3
    uxth r2,r2
    cmp r2,#0
    beq external
    str r2,[sp,#16]
    cmp r7,r4
    bne external
    cmp r5,#0
    bne external
// The parser stopped on a complete SDU or the final fragment.
    ldrb r0,[r7,#1]
    movs r1,#16
    tst r0,r1
    bne external
    ldr r0,[sp,#36]
    ldr r0,[r0]
    cmp r0,r7
    bne external
    movs r1,#1
    bl allocate
    cmp r0,#0
    beq fallback
    ldr r1,[r0,#12]
    ldr r3,[sp,#12]
    str r3,[sp,#8]
    ldrh r2,[r0]
copy:
    subs r2,#1
    ldrb r5,[r3,r2]
    strb r5,[r1,r2]
    bne copy
    movs r5,#0
    b saved
.org 0x84
done:
    add sp,#44
    pop {r4,r5,r6,r7,pc}
fallback:
    ldr r2,[sp,#16]
    ldr r3,[sp,#12]
external:
    movs r1,#0
    bl allocate
    cmp r0,#0
    beq rollback
saved:
    ldr r1,[sp,#4]
    lsls r2,r5,#2
    str r0,[r1,r2]
    adds r5,#1
    cmp r7,r4
    beq ready
    subs r7,#4
    ldr r7,[r7]
    b next_packet
rollback:
    cmp r5,#0
    beq free_vector
    subs r5,#1
    ldr r1,[sp,#4]
    lsls r2,r5,#2
    ldr r1,[r1,r2]
    ldr r0,[sp,#20]
    ldr r0,[r0,#16]
    ldr r2,release
    ldr r2,[r2]
    blx r2
    b rollback
ready:
    movs r7,#0
    subs r5,#1
submit:
    ldr r0,[sp,#4]
    lsls r1,r7,#2
    ldr r1,[r0,r1]
    ldr r3,[sp,#20]
    ldr r0,timing
    ldrb r0,[r0,#2]
    lsls r0,r0,#24
    blt no_time
    ldr r0,[r3,#84]
    cmp r0,#0
    bne stamp
    ldr r0,clock
    ldr r0,[r0]
    subs r0,#150
    str r0,[r3,#84]
stamp:
    str r0,[r1,#8]
    cmp r7,r5
    bne no_time
    ldr r2,[r3,#16]
    ldr r2,[r2,#92]
    adds r0,r0,r2
    str r0,[r3,#84]
no_time:
    ldr r0,[r3,#16]
    movs r2,#0
    cmp r7,#0
    bne middle
    movs r2,#2
middle:
    cmp r7,r5
    bne not_last
    adds r2,#4
not_last:
    movs r3,#0
    ldr r6,[sp,#8]
    cmp r6,#0
    bne enqueue
    cmp r5,r7
    beq attach
    ldr r6,mode
    ldrb r6,[r6]
    cmp r6,#0
    bne enqueue
attach:
    ldr r6,[sp,#36]
    str r4,[r6,#24]
    ldr r3,callback
    ldr r3,[r3]
enqueue:
    ldr r6,submit_slot
    ldr r6,[r6]
    blx r6
    adds r7,#1
    cmp r7,r5
    bls submit
complete:
// A copied SDU has no deferred callback. Release its source once.
    ldr r1,[sp,#8]
    cmp r1,#0
    beq free_vector
    ldr r0,[sp,#36]
    str r4,[r0,#24]
    ldr r2,callback
    ldr r2,[r2]
    blx r2
free_vector:
    ldr r0,[sp,#4]
    ldr r1,vector_free
    ldr r1,[r1]
    blx r1
    b done
allocate:
    ldr r0,[sp,#20]
    ldr r0,[r0,#16]
    ldr r6,alloc_slot
    ldr r6,[r6]
    bx r6
endcode:
.org 0x14c
.org 0x150
payload: .word 0
.org 0x158
vector_alloc: .word 0
alloc_slot: .word 0
release: .word 0
mode: .word 0
timing: .word 0
clock: .word 0
submit_slot: .word 0
vector_free: .word 0
.org 0x3c4
callback: .word 0
