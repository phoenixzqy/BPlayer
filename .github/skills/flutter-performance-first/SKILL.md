---
name: flutter-performance-first
description: Design, implement, measure, and review BPlayer Flutter code with startup, frame time, memory, battery, network, storage, and audio continuity treated as correctness constraints. Use before every runtime or UI change.
---

# Flutter performance-first development

This skill adapts the performance-first discipline from Voltix to Flutter:
define a budget before implementation, keep idle work asleep, bound every
resource, measure representative behavior, and reject regressions rather than
optimizing after features accumulate.

## Set the budget first

For each feature, state the affected budgets:

- **Frames:** target smooth interaction at the display refresh rate. Avoid UI
  and raster work that exceeds the frame budget; investigate every repeatable
  jank cluster in profile mode.
- **Startup:** do only what is required for the first useful library/player
  frame. Defer network refreshes, large database scans, artwork decoding, and
  nonessential service initialization.
- **Idle CPU/battery:** a paused player and unchanged screen should trend toward
  no application work. No fast polling, perpetual animation, or redundant state
  publication.
- **Memory:** album lists, search pagination, images, decoded artwork, event
  streams, and download queues must be bounded. Memory must return toward a
  stable level after repeated navigation.
- **Network:** cache stable metadata, deduplicate in-flight requests, paginate,
  back off on failure, and never refresh temporary playback URLs until needed.
- **Disk:** use explicit cache and download quotas. Clean partial files and bound
  logs, database growth, thumbnails, and stale metadata.
- **Audio:** UI work, imports, downloads, and database maintenance must not
  interrupt, restart, or starve playback.

## Flutter implementation rules

- Keep widget `build` methods pure and cheap. Move I/O and parsing out of the UI
  isolate and avoid rebuilding subtrees whose inputs did not change.
- Use granular state selection and immutable state. Do not broadcast high-rate
  playback position updates through the entire application tree.
- Separate the high-frequency progress display from low-frequency album and
  queue state. Throttle visual progress to what a human can observe while
  preserving precise player state internally.
- Use lazy builders for lists and grids. Paginate search and collections.
- Explicitly disable libmpv `cache-on-disk` before opening media. With disk
  caching enabled, demuxer byte limits bound metadata, not the append-only disk
  payload. Set forward/backward RAM limits per demuxer, including external audio.
- Decode and cache artwork at its rendered size. Avoid retaining original-size
  images when thumbnails suffice.
- Parse large responses and perform expensive transformations in an isolate
  only when measurement shows UI-isolate pressure; isolates have startup and
  transfer cost.
- Batch SQLite writes in transactions. Add indexes from measured query plans,
  not guesses. Never query per row while building a list.
- Bound concurrent imports and downloads. Apply cancellation, backpressure, and
  exponential backoff with jitter.
- Dispose controllers, subscriptions, timers, players, database watchers, and
  platform channels at their owning lifecycle boundary.
- Use event-driven updates. Every timer and periodic task needs a documented
  frequency, owner, stop path, and reason it cannot be event-driven.

## Measurement workflow

Measure profile or release builds, not debug builds:

1. Capture a baseline for a named scenario and fixed dataset.
2. Exercise cold start, warm start, a 500-track album, rapid scrolling, search,
   playback while navigating, repeated artwork loading, and concurrent download.
3. Use Flutter DevTools Performance, CPU Profiler, Memory, and Network views.
4. Record frame jank, CPU hotspots, allocations/retained objects, RSS trend,
   request counts/bytes, startup timing, and artifact size relevant to the
   change.
5. Repeat the same workload after the change. Do not claim an improvement from
   incomparable runs.

For Windows process-level evidence, use the checked-in bounded sampler with a
verified PID of the app you launched:

```powershell
& .github/scripts/measure-windows.ps1 -ProcessId 12345 `
  -Seconds 60 -Scenario paused-library -Build COMMIT_ID `
  -OutputPath C:\scratch\bplayer-idle.json
```

Use a new output filename each time. This measures interval CPU deltas for the
root process (100% = one logical core), resident working set, private bytes and
handles. It neither includes children/GPU usage nor substitutes for Dart heap
and frame evidence. Sampling gaps and process exits must fail visibly rather
than become zero cost. Repeat matched trials before claiming a speedup.

Add integration performance tests for repeatable hot interactions using
`IntegrationTestWidgetsFlutterBinding.traceAction`. Keep thresholds tolerant of
shared-runner noise, but fail deterministic regressions such as request count,
cache size, query count, object count, or unbounded growth.

## Review checklist

- No expensive synchronous work was added to build/layout/paint or playback
  callbacks.
- Rebuild scope and playback-position update frequency are bounded.
- Collections, caches, queues, retries, logs, and temporary files are bounded.
- Background work has cancellation and cannot outlive its owner.
- Idle behavior is event-driven.
- Startup work is deferred unless required for first use.
- Database and network operations avoid N+1 behavior.
- Artwork is decoded to display size and released when no longer useful.
- A representative Windows profile/build was measured.
- Platform-specific mobile risk is identified rather than inferred away from a
  Windows result.

## References

- [Flutter performance best practices](https://docs.flutter.dev/perf/best-practices)
- [Flutter UI performance](https://docs.flutter.dev/perf/ui-performance)
- [DevTools Performance view](https://docs.flutter.dev/tools/devtools/performance)
- [DevTools Memory view](https://docs.flutter.dev/tools/devtools/memory)
- [Measure performance with integration tests](https://docs.flutter.dev/cookbook/testing/integration/profiling)
- [Flutter app size](https://docs.flutter.dev/perf/app-size)
