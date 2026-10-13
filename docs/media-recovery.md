# Streaming, download recovery, and local diagnostics

BPlayer calls Bilibili's own consumer website and media servers directly. These
are **unofficial, community-observed web API contracts**, not the approved public
Open Platform API and not a third-party proxy. The adapter can break when
Bilibili changes its website, signing requirements, content policy, or risk rules.

## Streaming

The native demuxer prefetches a target of **300 seconds after the current playback
point** in its background thread. Playback starts as soon as the initial media
is ready; it does not wait for the whole buffer. Forward packets are bounded to
32 MiB and backward packets to 4 MiB per demuxer. Audio normally fits the full
five minutes. High-bitrate video may reach the byte limit sooner; separate video
and audio demuxers together can retain up to 72 MiB of packets. Native decoder,
frame and networking memory are additional. Disk caching stays disabled.

FFmpeg reconnects interrupted reads at their current byte offset, including
transient HTTP 408/500/502/503/504, behind buffered playback. Reconnects have a
three-attempt, 15-second total delay budget. Expired CDN capabilities still use
fresh Bilibili resolution and the existing 2/4/8-second controller retry policy,
preserving the listening position. Authentication, restrictions, verification,
and risk-control errors remain explicit. A connection outage longer than the
usable buffer can still interrupt playback.

## Downloads

The queue has one active transfer. As a conservative client policy, Bilibili
jobs start at least five seconds apart and at most five times per five-minute
window. A retry counts as another job start. These limits are **not a published
Bilibili allowance** and cannot guarantee that a server will accept a request.

Temporary transport failures get at most three automatic retries with 2/4/8
seconds plus jitter. Every retry obtains fresh permission and media URLs, then
resumes validated partial data. A changed resource or invalid audio cannot reuse
its old bytes. No cookies or signed media URLs are saved in recovery metadata.

HTTP 412/429 and observed API rate-control codes pause the entire queue for
increasing cooldowns (normally 60, then 120 seconds, plus jitter). A supplied
`Retry-After` takes precedence when longer. Two unsuccessful cooldown retries
pause the remaining chapters for manual resume instead of rejecting the rest of
the album in a rapid sequence. Bucket and cooldown timestamps are saved in the
account workspace, so restarting does not reset them. Repeated CDN capability rejections also hold the
remaining queue after its retry budget. Verification challenges are never
retried automatically; use Bilibili's official app. Pause/cancel/shutdown cancel
pending timers immediately and retain validated partial bytes.

No official public download-count threshold or suspension duration was found.
Community error documentation reviewed **2026-10-13** describes `-412` as
server IP risk control, `-509` as exceeding limits, and `-352` as verification
failure. That supports conservative cooldown handling, but does not prove the
cause of a particular CDN 403. CDN capability expiry, removed content,
entitlement, networking, and throttling can all look like a failed download.
Local failure reports distinguish observed HTTP/API codes and retry behavior.

## Failure logs

Open **Settings → Failure logs**. Reproduce the failure, refresh the page, then
use **Copy logs** and paste the report into a GitHub issue. **Copy log path**
copies the app-private file's path on the device; mobile file browsers may not
have access to that directory, so copying the report is the easiest option.
Nothing is sent automatically.

Logs belong to the verified account workspace and survive logout. Two rotating
files retain at most 512 KiB; the report exports at most 64 KiB and the page shows
a bounded recent preview. A maximum of 64 writes can be queued. Reports include
UTC time, operation, stable failure category, HTTP/API codes, retry delays,
media mode, playback position, and saved bytes where available. They omit
cookies, tokens, signed URLs, raw native errors, response bodies, titles, account
IDs, stack traces, and device paths. The separately copied device path can
contain an account identifier or OS username; review it before posting publicly.

## References

- [Bilibili Open Platform](https://open.bilibili.com/)
- [Community error-code documentation](https://github.com/bilibili-plugins/bilibili-api-collect/blob/master/docs/misc/errcode.md)
- [mpv cache and demuxer options](https://mpv.io/manual/stable/)
- [FFmpeg HTTP reconnect options](https://ffmpeg.org/ffmpeg-protocols.html#http)

Native Windows fixtures validate prefetch/reconnect and decoded audio. Windows
layout checks do not prove mobile screen-off playback or download survival when
the OS suspends the app; native Android/iOS release verification remains required.
