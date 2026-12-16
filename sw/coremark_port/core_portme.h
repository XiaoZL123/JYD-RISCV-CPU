#ifndef CORE_PORTME_H
#define CORE_PORTME_H

#include <stddef.h>
#include <stdint.h>

#define HAS_FLOAT           0
#define HAS_TIME_H          0
#define USE_CLOCK           0
#define HAS_STDIO           0
#define HAS_PRINTF          0

#define SEED_METHOD         SEED_VOLATILE
#define MEM_METHOD          MEM_STATIC
#define MULTITHREAD         1
#define USE_PTHREAD         0
#define USE_FORK            0
#define USE_SOCKET          0

#define MAIN_HAS_NOARGC     1
#define MAIN_HAS_NORETURN   0

#define COMPILER_VERSION    "riscv-none-elf-gcc-15.2.0"
#define COMPILER_FLAGS      "-O2 -march=rv32i"
#define MEM_LOCATION        "STATIC"

typedef int16_t             ee_s16;
typedef uint16_t            ee_u16;
typedef int32_t             ee_s32;
typedef double              ee_f32;
typedef uint8_t             ee_u8;
typedef uint32_t            ee_u32;
typedef uintptr_t           ee_ptr_int;
typedef size_t              ee_size_t;

#define align_mem(x)        (void *)(4 + (((ee_ptr_int)(x) - 1) & ~3))

typedef uint32_t            CORE_TICKS;
#define CORETIMETYPE        uint32_t
#define EE_TICKS_PER_SEC    1000

typedef struct CORE_PORTABLE_S {
    ee_u8 portable_id;
} core_portable;

extern ee_u32 default_num_contexts;

void portable_init(core_portable *p, int *argc, char *argv[]);
void portable_fini(core_portable *p);
int  ee_printf(const char *fmt, ...);

/* Declared by CoreMark (coremark.h declares time_in_secs returning secs_ret) */
void start_time(void);
void stop_time(void);
CORE_TICKS get_time(void);

#endif /* CORE_PORTME_H */
