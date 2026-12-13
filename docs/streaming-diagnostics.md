# Triage streaming failures

Ask the reporter to reproduce once, then copy **Settings → Failure logs → Copy logs**. Include whether it followed a seek, screen lock, or network switch and whether the same chapter played in Bilibili at the time. Do not ask for raw native logs, signed media URLs, cookies, or the separately copyable local log path. Release builds stamp the build number on each new event so a report can contain failures from multiple versions.

| Event | What it tells you |
| --- | --- |
| `httpResponse` | The native player observed the given HTTP status. `stage` tells you whether it was opening, seeking, or reading an active stream. It does not mean a reconnect was scheduled. |
| `nativeReconnectScheduled` | FFmpeg reported a pending reconnect. `byteOffset` and `delaySeconds` describe that attempt, not whether it worked. |
| `prematureEnd` / `transportWarning` | The native player reported a truncated response or a transport error it could let FFmpeg handle without immediately stopping playback. |
| `cdnProbePassed` / `cdnProbeFailed` | A bounded one-byte range request passed or failed for a candidate from the current provider response. `probeFailure` distinguishes transport, TLS, timeout, HTTP, and invalid range/body failures; `probeElapsedMs` shows how long the request took. A successful probe does not guarantee a successful open or seek. |
| `cdnFailover` | Playback is opening another candidate from the same response. This does not consume a fresh-resolution retry. |
| `retry` → `retryResolving` → `retryOpening` | The controller scheduled a reopen, requested a source, and received one, respectively. Compare `sourceChanged` (URL equality, not headers) and `cdnHostChanged` against the previous resolved stream. A `failure` at `stage: resolve` means the provider step failed before the next media open. |
| `retryOpened` → `recovered` | Opening alone does not prove audio resumed. `recovered` records advancing playback after the reopen. `retryExhausted` and `retryCancelled` distinguish hitting the retry limit from abandoning a scheduled attempt. |

`cdn` is the family of the configured URL, not a hostname or confirmation of the post-redirect endpoint. `secondsUntilExpiry` is the configured Bilibili URL’s `deadline` relative to the device clock, when that hint is available. A negative value supports expiry; a 403 on a changed URL with time remaining points elsewhere but does not by itself prove an entitlement, geographic, or CDN policy decision. The native export omits these URL-specific fields when a video has a separate audio URL and the warning cannot be attributed to either one.

Older records may still use `prefetchRetry`; that label alone does not establish a reconnect. The export remains local, bounded, and manually shared.
