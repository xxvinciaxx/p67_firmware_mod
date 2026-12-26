/* Emulator-only module with no firmware addresses or imports.
 * Each entry uses a cross-section call and tail jump, then returns.
 * The constructor increments a private word twice. The finalizer undoes it. */
.syntax unified
.thumb
.section .text.first,"ax",%progbits
.global first
.thumb_func
first:
    push {r4, lr}
    movw r0, :lower16:words
    movt r0, :upper16:words
    ldr r0, [r0, #20]
    bl increment
    pop.w {r4, lr}
    b.w increment

.thumb_func
decrement:
    ldr r1, [r0]
    subs r1, #1
    str r1, [r0]
    bx lr

.section .text.second,"ax",%progbits
.thumb_func
increment:
    ldr r1, [r0]
    adds r1, #1
    str r1, [r0]
    bx lr

.thumb_func
finish:
    push {r4, lr}
    movw r0, :lower16:state
    movt r0, :upper16:state
    bl decrement
    pop.w {r4, lr}
    b.w decrement

.section .rodata.words,"a",%progbits
.p2align 2
words:
    .word first
    .word words + 8
    .reloc ., R_ARM_NONE, first
    .word 123
    .reloc ., R_ARM_TARGET1, first
    .word 0
    .reloc ., R_ARM_PREL31, first
    .word 0
    .word state

.section .data.check,"aw",%progbits
.p2align 2
state:
    .word 7

.section .init_array,"aw",%init_array
.p2align 2
    .word first

.section .fini_array,"aw",%fini_array
.p2align 2
    .word finish
