/* Link-only Thumb fixture. No firmware addresses or imports. */
.syntax unified
.thumb
.section .text.first,"ax",%progbits
.global first
.thumb_func
first:
    movw r0, :lower16:words
    movt r0, :upper16:words
    bl second
    b.w second

.section .text.second,"ax",%progbits
.thumb_func
second:
    bl first
    b.w first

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

.section .init_array,"aw",%init_array
    .word first
