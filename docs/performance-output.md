# Media and refresh hot paths

The live gradient already presents through a Metal layer at 30 Hz and the waveform uses compositor animations. Both stop when hidden, sleeping, or under reduced motion / low power policies. These policies and refresh intervals are preserved.

- Gradient configuration now looks up and retargets its palette only when its key, accent, artwork availability, or reduced-motion snap changes. Playback, geometry and visibility updates no longer repeat palette work or restart its interpolation.
- Waveform visibility and reduced-motion changes update motion without rebuilding geometry, colors, shadows or removing active animations. The 49 height samples per bar are cached for the supported one-to-eight-bar configurations. A seven-bar restart avoids 686 sine evaluations after cache warmup.
- Calendar week bounds, event arrays and date-strip arrays publish only when different. Repeated event-store notifications still fetch current events but no longer invalidate unchanged views.
- Weather allows one fetch at a time and publishes only a changed snapshot. The 25-minute refresh and 60-second freshness guard remain intact.
- Clipboard polling remains at 0.65 seconds. Its existing change-count guard avoids reading text, types and frontmost-app metadata on idle ticks. Retention processing now builds a local result and publishes once only when items actually change; unchanged pruning avoids three observable mutations.

A release-optimized, standalone waveform microbenchmark on 2026-12-12 requested 20,000 49-sample arrays, cycling through seven bars. Recomputing took 7.75 ms; warmed cached lookup took 0.12 ms (about 64× less elapsed time in this isolated operation). Both checksums matched. These are wall-clock microbenchmark results, not app CPU measurements or predicted whole-app speedups. CPU profiling and interactive rendering measurements are unavailable in this shell.

Validation uses mock hardware only. Real output devices, system volume and playback are never changed by the checks or demo timelines.
