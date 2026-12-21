#include <Rts.h>

/* Configure GHC 9.12 Wasm reactor RTS before GHC's default JSFFI/fexport
 * constructors run, because -rtsopts / -with-rtsopts have no effect under
 * -no-hs-main -optl-mexec-model=reactor (M84 Phase 2 / P-MEM-02).
 *
 * Empirical 7-config sweep on Chromium 390x844 (CPU 4x) selected -F1.3 -A512k -I0
 * over copying defaults (-F2.0 -A4m) and compacting GC (-c -F1.3 -A256k):
 *   default (-F2.0 -A4m):  877.0 ms | 4.5 KiB 12.56 | 228 KiB 16.06 | 1.11 MiB 20.50 MiB
 *   -F1.3 -A512k -I0:      868.8 ms | 4.5 KiB  8.94 | 228 KiB 11.06 | 1.11 MiB 14.94 MiB
 *   -c -F1.3 -A256k -I0:   899.2 ms | 4.5 KiB  8.63 | 228 KiB 10.38 | 1.11 MiB 14.50 MiB
 * RtsOptsAll also allows runtime override via the WASI GHCRTS environment variable.
 */
__attribute__((constructor(101)))
static void tamatsuzura_init_ghc_rts(void) {
    static char prog[] = "tamatsuzura-client";
    static char *argv[] = { prog, 0 };
    char **pargv = argv;
    int argc = 1;
    RtsConfig conf = defaultRtsConfig;
    conf.rts_opts_enabled = RtsOptsAll;
    conf.rts_opts = "-F1.3 -A512k -I0";
    hs_init_ghc(&argc, &pargv, conf);
}
