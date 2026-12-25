# Measurements

Made with `python3 -I tests/measure.py ./vein` on an Apple Silicon Mac with 24 GB of memory and macOS
26.7. The page is local, with 2,000 short paragraphs. Memory is the physical footprint a few seconds
after the last page loads. "With WebKit" adds the web, GPU and network processes working for Vein.
WebKit gives each tab its own web process. "Later launch" is the median once the block rules are
compiled.

| After | Binary | First launch | Later launch | App, 1 tab | With WebKit, 1 tab | With WebKit, 10 tabs | 10 tabs, 9 asleep |
|---|---|---|---|---|---|---|---|
| Tabs | 1.71 MB | 2.7 s | 270 ms | 28 MB | 81 MB | 270 MB | |
| Sleeping tabs | 1.88 MB | 2.6 s | 223 ms | 32 MB | 83 MB | 327 MB | 135 MB |
| Phase 1 | 1.96 MB | 2.1 s | 217 ms | 32 MB | 83 MB | 325 MB | 123 MB |

At the end of phase 1 the app bundle, with its icon, takes 2.1 MB on disk. The app itself uses 58 MB with
10 tabs. Do not run two measurements at once: each would count some of the other's WebKit processes.

Launch times vary by some 50 ms between runs. The version before the address bar and tabs measured
184 to 238 ms the same way, with a 1.44 MB binary.
