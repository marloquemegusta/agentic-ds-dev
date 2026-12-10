/* DS timing bench: small loops with known memory traffic, timed with a
 * cascaded hardware timer at the 33.514 MHz bus clock. The same ROM runs on
 * the console and in the emulator; the ratio per test tells which kind of
 * work the emulator over- or under-charges.
 *
 * Results: g_bench (read by scenarios/bench.json), the lower screen, and
 * sd:/ or fat:/dungeonds_timing.log on the SD card when there is one. */
#include <nds.h>
#include <fat.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>

#define NT 24
#define REPS 3
#define FRAME_TICKS 560190u

static const char *const k_names[NT] = {
    "alu_itcm_arm",   /* 0  pure ALU, ARM code in ITCM */
    "alu_ram_thumb",  /* 1  same ALU loop, Thumb code in main RAM (icache) */
    "rd32_seq_64k",   /* 2  main RAM sequential 32-bit reads, 64 KB (dcache line fills) */
    "rd32_hot_2k",    /* 3  2 KB read 32 times (dcache hits) */
    "rd32_stride",    /* 4  4096 reads, 1056-byte stride over 128 KB (misses) */
    "wr32_seq_64k",   /* 5  main RAM sequential 32-bit writes */
    "wr16_seq_64k",   /* 6  main RAM sequential 16-bit writes */
    "vwr16_seq_64k",  /* 7  VRAM sequential 16-bit writes */
    "vwr32_seq_64k",  /* 8  VRAM sequential 32-bit writes */
    "vstm_64k",       /* 9  VRAM 8-word STMIA bursts */
    "vrd16_seq_64k",  /* 10 VRAM sequential 16-bit reads */
    "blit16_cold",    /* 11 RAM -> VRAM halfword copy, 64 KB source */
    "blit16_hot",     /* 12 RAM -> VRAM halfword copy, 512 B source (cached) */
    "blit16_skip",    /* 13 RAM -> VRAM copy skipping zero pixels (50% transparent) */
    "dtcm_rw",        /* 14 DTCM read-modify-write, 4 KB x 16 */
    "dma_ram2vram",   /* 15 DMA3 64 KB main RAM -> VRAM */
    "memcpy_64k",     /* 16 memcpy main RAM -> main RAM 64 KB */
    "div32_4k",       /* 17 4096 hardware divisions */
    "fill_vram_96k",  /* 18 swiFastCopy fill of a 256x192 16-bit page */
    "struct_rmw",     /* 19 Thumb code updating 256 64-byte structs x 16 (game logic) */
    "rd16_seq_64k",   /* 20 main RAM 16-bit sequential reads */
    "vwr16_rmw",      /* 21 VRAM read+write same halfword (blend) */
    "alu_ram_arm",    /* 22 ALU loop, ARM code in main RAM */
    "mul_itcm",       /* 23 MUL/MLA chain in ITCM */
};

/* Scenarios read this: done, reps, then NT minimum tick counts (int32 each). */
volatile struct {
    int32_t done;
    int32_t dsi;      /* 1 = running in DSi mode (16 MB RAM, SCFG) */
    int32_t clk;      /* REG_SCFG_CLK in DSi mode, else -1 */
    int32_t reps;
    int32_t ticks[NT];
    int32_t casc_k;   /* overflows of TIMER0 (65536 ticks each) during the cascade test, from TIMER2/3 */
    int32_t casc_t1;  /* TIMER1 (cascaded on TIMER0, reload 0xFFFC) at the end */
    int32_t casc_ok;  /* 1 if casc_t1 == 0xFFFC + casc_k % 4 */
} g_bench;

static uint32_t s_ram[32768] __attribute__((aligned(32)));      /* 128 KB in main RAM */
static uint32_t s_ram2[16384] __attribute__((aligned(32)));     /* 64 KB */
DTCM_BSS static uint32_t s_dtcm[1024];
static volatile uint32_t s_sink;

static inline void t_start(void) {
    TIMER2_CR = 0;
    TIMER3_CR = 0;
    TIMER2_DATA = 0;
    TIMER3_DATA = 0;
    TIMER3_CR = TIMER_ENABLE | TIMER_CASCADE;
    TIMER2_CR = TIMER_ENABLE | TIMER_DIV_1;
}
static inline uint32_t t_read(void) {
    uint32_t hi, lo, hi2;
    do {
        hi = TIMER3_DATA;
        lo = TIMER2_DATA;
        hi2 = TIMER3_DATA;
    } while (hi != hi2);
    return (hi << 16) | lo;
}

#define VRAM16 ((volatile uint16_t *)0x06800000)   /* bank A in LCD mode */
#define VRAM32 ((volatile uint32_t *)0x06800000)

__attribute__((target("arm"), noinline)) ITCM_CODE static uint32_t k_alu_itcm(int n) {
    uint32_t x = 1;
    for (int i = 0; i < n; i++) { x += (uint32_t)i; x ^= x << 3; x -= x >> 7; }
    return x;
}
__attribute__((target("thumb"), noinline)) static uint32_t k_alu_ram_thumb(int n) {
    uint32_t x = 1;
    for (int i = 0; i < n; i++) { x += (uint32_t)i; x ^= x << 3; x -= x >> 7; }
    return x;
}
__attribute__((target("arm"), noinline)) static uint32_t k_alu_ram_arm(int n) {
    uint32_t x = 1;
    for (int i = 0; i < n; i++) { x += (uint32_t)i; x ^= x << 3; x -= x >> 7; }
    return x;
}
__attribute__((target("arm"), noinline)) ITCM_CODE static uint32_t k_mul_itcm(int n) {
    uint32_t x = 3, y = 7;
    for (int i = 0; i < n; i++) { x = x * y + (uint32_t)i; y = y * 5 + x; }
    return x ^ y;
}
__attribute__((target("arm"), noinline)) ITCM_CODE static uint32_t k_rd32(const volatile uint32_t *p, int n, int stride_words, int wrap_mask) {
    uint32_t s = 0;
    int idx = 0;
    for (int i = 0; i < n; i++) { s += p[idx]; idx = (idx + stride_words) & wrap_mask; }
    return s;
}
__attribute__((target("arm"), noinline)) ITCM_CODE static uint32_t k_rd16(const volatile uint16_t *p, int n) {
    uint32_t s = 0;
    for (int i = 0; i < n; i++) s += p[i];
    return s;
}
__attribute__((target("arm"), noinline)) ITCM_CODE static void k_wr32(volatile uint32_t *p, int n) {
    for (int i = 0; i < n; i++) p[i] = (uint32_t)i;
}
__attribute__((target("arm"), noinline)) ITCM_CODE static void k_wr16(volatile uint16_t *p, int n) {
    for (int i = 0; i < n; i++) p[i] = (uint16_t)i;
}
__attribute__((target("arm"), noinline)) ITCM_CODE static void k_stm(uint32_t *p, int bursts) {
    __asm__ __volatile__(
        "mov r2, #0\n\tmov r3, #0\n\tmov r4, #0\n\tmov r5, #0\n\t"
        "mov r6, #0\n\tmov r7, #0\n\tmov r8, #0\n\tmov r12, #0\n\t"
        "1:\n\tstmia %[q]!, {r2-r8, r12}\n\tsubs %[b], %[b], #1\n\tbne 1b"
        : [q] "+r"(p), [b] "+r"(bursts)
        :
        : "r2", "r3", "r4", "r5", "r6", "r7", "r8", "r12", "memory", "cc");
}
__attribute__((target("arm"), noinline)) ITCM_CODE static void k_blit16(volatile uint16_t *d, const uint16_t *s, int n, int smask) {
    for (int i = 0; i < n; i++) d[i] = s[i & smask];
}
__attribute__((target("arm"), noinline)) ITCM_CODE static void k_blit16_skip(volatile uint16_t *d, const uint16_t *s, int n, int smask) {
    for (int i = 0; i < n; i++) { uint16_t c = s[i & smask]; if (c) d[i] = c; }
}
__attribute__((target("arm"), noinline)) ITCM_CODE static void k_vrmw(volatile uint16_t *d, int n) {
    for (int i = 0; i < n; i++) d[i] = (uint16_t)(((d[i] & 0x7BDE) >> 1) | 0x8000);
}
__attribute__((target("arm"), noinline)) ITCM_CODE static uint32_t k_dtcm(int passes) {
    uint32_t s = 0;
    for (int p = 0; p < passes; p++)
        for (int i = 0; i < 1024; i++) { s_dtcm[i] += (uint32_t)p; s += s_dtcm[i]; }
    return s;
}
__attribute__((target("arm"), noinline)) ITCM_CODE static uint32_t k_div(int n) {
    uint32_t s = 0;
    for (int i = 1; i <= n; i++) s += (uint32_t)div32(1000000 + i * 7, i);
    return s;
}
typedef struct { int32_t x, y, vx, vy, hp, state, timer, target; int32_t pad[8]; } Ent;
__attribute__((target("thumb"), noinline)) static uint32_t k_struct(Ent *e, int count, int passes) {
    uint32_t s = 0;
    for (int p = 0; p < passes; p++)
        for (int i = 0; i < count; i++) {
            Ent *q = &e[i];
            q->x += q->vx; q->y += q->vy;
            if (q->x < 0 || q->x > (256 << 8)) q->vx = -q->vx;
            if (--q->timer <= 0) { q->timer = 30 + (i & 7); q->state = (q->state + 1) & 3; }
            s += (uint32_t)q->hp;
        }
    return s;
}

/* Cascaded-timer check: TIMER1 counts TIMER0 overflows and wraps to its reload (period 4).
 * Three CpuFastSet fills (each a single long BIOS call) span several TIMER0 overflows. */
static void cascade_test(void) {
    static uint32_t zero;
    int ime = REG_IME;
    REG_IME = 0;
    TIMER0_CR = 0;
    TIMER1_CR = 0;
    TIMER0_DATA = 0;
    TIMER1_DATA = 0xFFFC;
    TIMER1_CR = TIMER_ENABLE | TIMER_CASCADE;
    t_start();
    TIMER0_CR = TIMER_ENABLE | TIMER_DIV_1;
    for (int i = 0; i < 3; i++) swiFastCopy(&zero, (void *)VRAM32, COPY_MODE_FILL | (256 * 192 * 2 / 4));
    uint32_t dt = t_read();
    uint32_t t1 = TIMER1_DATA;
    TIMER0_CR = 0;
    TIMER1_CR = 0;
    REG_IME = ime;
    g_bench.casc_k = (int32_t)(dt >> 16);
    g_bench.casc_t1 = (int32_t)t1;
    g_bench.casc_ok = (t1 == 0xFFFCu + ((dt >> 16) & 3u)) ? 1 : 0;
}

static uint32_t run_test(int t) {
    uint32_t r = 0, t0;
    volatile uint16_t *v16 = VRAM16;
    const uint16_t *ram16 = (const uint16_t *)s_ram;
    t_start();
    t0 = t_read();
    switch (t) {
    case 0: r = k_alu_itcm(65536); break;
    case 1: r = k_alu_ram_thumb(65536); break;
    case 2: r = k_rd32(s_ram, 16384, 1, 16383); break;
    case 3: r = k_rd32(s_ram, 16384, 1, 511); break;
    case 4: r = k_rd32(s_ram, 4096, 264, 32767); break;
    case 5: k_wr32(s_ram2, 16384); break;
    case 6: k_wr16((volatile uint16_t *)s_ram2, 32768); break;
    case 7: k_wr16(v16, 32768); break;
    case 8: k_wr32(VRAM32, 16384); break;
    case 9: k_stm((uint32_t *)VRAM32, 2048); break;
    case 10: r = k_rd16(v16, 32768); break;
    case 11: k_blit16(v16, ram16, 32768, 32767); break;
    case 12: k_blit16(v16, ram16, 32768, 255); break;
    case 13: k_blit16_skip(v16, ram16, 32768, 32767); break;
    case 14: r = k_dtcm(16); break;
    case 15: DC_FlushRange(s_ram, 65536); dmaCopyWords(3, s_ram, (void *)VRAM32, 65536); break;
    case 16: memcpy(s_ram2, s_ram, 65536); break;
    case 17: r = k_div(4096); break;
    case 18: { static uint32_t zero; swiFastCopy(&zero, (void *)VRAM32, COPY_MODE_FILL | (256 * 192 * 2 / 4)); } break;
    case 19: r = k_struct((Ent *)s_ram2, 256, 16); break;
    case 20: r = k_rd16((const volatile uint16_t *)s_ram, 32768); break;
    case 21: k_vrmw(v16, 32768); break;
    case 22: r = k_alu_ram_arm(65536); break;
    case 23: r = k_mul_itcm(65536); break;
    }
    uint32_t dt = t_read() - t0;
    s_sink += r;
    return dt;
}

int main(void) {
    videoSetMode(MODE_0_2D);
    vramSetBankA(VRAM_A_LCD);
    consoleDemoInit();
    printf("DS timing bench\n");

    for (int i = 0; i < 32768; i++) s_ram[i] = (i & 1) ? 0 : 0x00010001u * (uint32_t)(i & 0x7FFF);
    for (int i = 0; i < 16384; i++) s_ram2[i] = (uint32_t)i;
    for (int i = 0; i < 1024; i++) s_dtcm[i] = (uint32_t)i;

    uint32_t best[NT];
    for (int t = 0; t < NT; t++) best[t] = 0xFFFFFFFFu;
    for (int rep = 0; rep < REPS; rep++) {
        for (int t = 0; t < NT; t++) {
            swiWaitForVBlank();
            int ime = REG_IME;
            REG_IME = 0;
            uint32_t dt = run_test(t);
            REG_IME = ime;
            if (dt < best[t]) best[t] = dt;
        }
        g_bench.reps = rep + 1;
    }
    for (int t = 0; t < NT; t++) g_bench.ticks[t] = (int32_t)best[t];
    cascade_test();
    g_bench.dsi = isDSiMode() ? 1 : 0;
    g_bench.clk = isDSiMode() ? (int32_t)REG_SCFG_CLK : -1;
    g_bench.done = 1;

    consoleClear();
    printf("dsi=%ld scfg_clk=%lx\n", (long)g_bench.dsi, (unsigned long)g_bench.clk);
    printf("ticks @33.514MHz (min of %d)\n", REPS);
    printf("cascade k=%ld t1=%lx ok=%ld\n", (long)g_bench.casc_k, (unsigned long)g_bench.casc_t1, (long)g_bench.casc_ok);
    for (int t = 0; t < NT; t++) printf("%-14s%9lu\n", k_names[t], (unsigned long)best[t]);

    if (fatInitDefault()) {
        static const char *const paths[] = { "sd:/dungeonds_timing.log", "fat:/dungeonds_timing.log", "/dungeonds_timing.log" };
        FILE *f = NULL;
        const char *used = "none";
        for (int i = 0; i < 3 && !f; i++) { f = fopen(paths[i], "ab"); if (f) used = paths[i]; }
        if (f) {
            fprintf(f, "BENCH reps=%d dsi=%ld scfg_clk=%lx\n", REPS, (long)g_bench.dsi, (unsigned long)g_bench.clk);
            for (int t = 0; t < NT; t++) fprintf(f, "%s %lu\n", k_names[t], (unsigned long)best[t]);
            fclose(f);
            printf("log: %s\n", used);
        } else printf("log: fopen failed\n");
    } else printf("log: no FAT\n");
    while (1) swiWaitForVBlank();
    return 0;
}
