# Media and refresh hot paths

The live gradient already presents through a Metal layer at 30 Hz and the waveform updates layer paths through a 30 Hz display link. Both stop when hidden, sleeping, or under reduced motion / low power policies. These policies and refresh intervals are preserved.

- Gradient configuration now looks up and retargets its palette only when its key, accent, artwork availability, or reduced-motion snap changes. Playback, geometry and visibility updates no longer repeat palette work or restart its interpolation.
- Waveform rendering uses six compact or fourteen expanded columns. Inactive dot-matrix geometry is cached until its bounds change; visibility and power policies stop the display link and audio capture.
- Calendar week bounds, event arrays and date-strip arrays publish only when different. Repeated event-store notifications still fetch current events but no longer invalidate unchanged views.
- Weather allows one fetch at a time and publishes only a changed snapshot. The 25-minute refresh and 60-second freshness guard remain intact.
- Clipboard polling remains at 0.65 seconds. Its existing change-count guard avoids reading text, types and frontmost-app metadata on idle ticks. Retention processing now builds a local result and publishes once only when items actually change; unchanged pruning avoids three observable mutations.

Validation uses mock hardware only. Real output devices, system volume and playback are never changed by the checks or demo timelines.
