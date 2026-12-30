/* Minimal Nintendo DS game: text console on both screens plus a probe struct
 * that headless scenarios read from RAM (see scenarios/smoke.json). */
#include <stdint.h>
#include <stdio.h>
#include <nds.h>

#include "ds_log.h"
#include "logic.h"

/* new-game.ps1 sustituye esta linea por el nombre del juego. */
#define GAME_TITLE "NDS Game" /* DS_GAME_TITLE */

/* Scenarios assert on this struct: keep the field order (each is an int32). */
volatile struct {
    int32_t frame;
    int32_t presses_a;
    int32_t last_keys;
    int32_t touch_x;
    int32_t touch_y;
} g_probe;

int main(void)
{
    PrintConsole top, bottom;
    int32_t clicks = 0;

    /* El objetivo es la DS original a 67 MHz: en DSi se baja el reloj. */
    if (isDSiMode())
        setCpuClock(false);

    lcdMainOnTop(); /* pantalla principal arriba, la tactil abajo */
    videoSetMode(MODE_0_2D);
    videoSetModeSub(MODE_0_2D);
    vramSetBankA(VRAM_A_MAIN_BG);
    vramSetBankC(VRAM_C_SUB_BG);
    /* Not consoleDemoInit(): it reuses the current console and both screens
     * would print to the same one. */
    consoleInit(&top, 0, BgType_Text4bpp, BgSize_T_256x256, 31, 0, true, true);
    consoleInit(&bottom, 0, BgType_Text4bpp, BgSize_T_256x256, 31, 0, false, true);

    consoleSelect(&top);
    printf("%s\n", GAME_TITLE);
    consoleSelect(&bottom);
    DS_LOG("boot");

    while (1) {
        touchPosition touch;
        uint32_t down, held;

        swiWaitForVBlank();
        scanKeys();
        down = keysDown();
        held = keysHeld();

        g_probe.frame++;
        g_probe.last_keys = (int32_t)held;
        if (down & KEY_A) {
            g_probe.presses_a++;
            clicks = clamp_i32(clicks + 1, 0, 999);
            DS_LOG("A pressed, count=%ld", (long)g_probe.presses_a);
        }
        if (held & KEY_TOUCH) {
            touchRead(&touch);
            g_probe.touch_x = touch.px;
            g_probe.touch_y = touch.py;
        }

        consoleClear();
        printf("Pulsa A o toca aqui.\n\n");
        printf("A: %ld\nLapiz: %ld,%ld\n", (long)clicks,
                (long)g_probe.touch_x, (long)g_probe.touch_y);
    }
    return 0;
}
