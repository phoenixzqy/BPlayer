#!/usr/bin/env python3
"""Exercise the opt-in release playback probe on an owned Android emulator."""

import argparse
import http.client
import json
import math
import re
import struct
import subprocess
import threading
import time
import urllib.request
import urllib.error
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


PACKAGE = "dev.bplayer.bplayer"
BYTE_RATE = 48000
LENGTH = BYTE_RATE * 900
HEADER = struct.pack(
    "<4sI4s4sIHHIIHH4sI",
    b"RIFF", LENGTH + 36, b"WAVE", b"fmt ", 16, 1, 1,
    24000, BYTE_RATE, 2, 16, b"data", LENGTH,
)
SECOND = b"".join(
    struct.pack("<h", round(4000 * math.sin(2 * math.pi * 440 * i / 24000)))
    for i in range(24000)
)


class AudioHandler(BaseHTTPRequestHandler):
    bytes_sent = 0

    def log_message(self, *_):
        pass  # The fixture has no request/URL log.

    def do_GET(self):
        if self.path != "/synthetic.wav":
            self.send_error(404)
            return
        total = len(HEADER) + LENGTH
        start, end = 0, total - 1
        value = self.headers.get("Range")
        if value:
            match = re.fullmatch(r"bytes=(\d+)-(\d*)", value)
            if not match:
                self.send_error(416)
                return
            start = int(match[1])
            end = min(int(match[2]) if match[2] else end, end)
            if start > end:
                self.send_error(416)
                return
        self.send_response(206 if value else 200)
        self.send_header("Content-Type", "audio/wav")
        self.send_header("Content-Length", str(end - start + 1))
        self.send_header("Accept-Ranges", "bytes")
        if value:
            self.send_header("Content-Range", f"bytes {start}-{end}/{total}")
        self.end_headers()
        try:
            while start <= end:
                if start < len(HEADER):
                    chunk = HEADER[start:min(len(HEADER), end + 1)]
                else:
                    offset = (start - len(HEADER)) % len(SECOND)
                    chunk = SECOND[offset:offset + min(24000, end - start + 1)]
                self.wfile.write(chunk)
                self.wfile.flush()
                start += len(chunk)
                AudioHandler.bytes_sent += len(chunk)
                # Twice real time: screen-off must consume new network bytes,
                # not merely a fully preloaded 15-minute file.
                time.sleep(len(chunk) / (BYTE_RATE * 2))
        except (BrokenPipeError, ConnectionResetError):
            return  # Native seek/stop cancels the previous range request.


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--adb", required=True)
    parser.add_argument("--serial", default="emulator-5554")
    parser.add_argument("--screen-off-seconds", type=int, default=180)
    args = parser.parse_args()
    if args.screen_off_seconds < 150:
        parser.error("Screen-off coverage must exceed the reported 1-2 minute failure")

    def adb(*arguments):
        return subprocess.run(
            [args.adb, "-s", args.serial, *arguments],
            check=True, capture_output=True, text=True, timeout=30,
        ).stdout

    if adb("shell", "getprop", "ro.kernel.qemu").strip() != "1":
        parser.error("This destructive lifecycle probe is emulator-only")

    def state(action=None):
        request = urllib.request.Request(
            f"http://127.0.0.1:8765/{action or 'state'}",
            method="POST" if action else "GET",
        )
        with urllib.request.urlopen(request, timeout=30) as response:
            result = json.load(response)
        assert result["error"] is None, result
        assert result["nativeErrors"] == 0, result
        return result

    def wait_for(predicate):
        deadline = time.monotonic() + 20
        while time.monotonic() < deadline:
            result = state()
            if predicate(result) and not result["loading"]:
                return result
            time.sleep(0.25)
        raise AssertionError(f"Native playback condition timed out: {result}")

    def dispatch(command):
        adb("shell", "cmd", "media_session", "dispatch", command)

    def wait_for_android(predicate, description):
        deadline = time.monotonic() + 10
        while not predicate():
            if time.monotonic() >= deadline:
                raise AssertionError(f"Android did not finish {description}")
            time.sleep(0.25)

    def remove_task():
        stacks = adb("shell", "am", "stack", "list")
        match = re.search(rf"taskId=(\d+): {re.escape(PACKAGE)}/", stacks)
        assert match, stacks
        adb("shell", "am", "stack", "remove", match[1])
        wait_for_android(
            task_absent,
            "removing the app task",
        )

    def task_absent():
        return PACKAGE not in adb("shell", "am", "stack", "list")

    def wait_for_probe():
        deadline = time.monotonic() + 30
        while True:
            try:
                return state()
            except (http.client.RemoteDisconnected, ConnectionError, urllib.error.URLError) as error:
                if isinstance(error, urllib.error.HTTPError) or time.monotonic() >= deadline:
                    raise
                time.sleep(0.25)

    def foreground_service():
        services = adb("shell", "dumpsys", "activity", "services", PACKAGE)
        owned = False
        for line in services.splitlines():
            if line.lstrip().startswith("* ServiceRecord"):
                owned = f"{PACKAGE}/com.ryanheise.audioservice.AudioService" in line
            if owned and "isForeground=true" in line:
                return True
        return False

    def media_session_inactive():
        sessions = adb("shell", "dumpsys", "media_session").split(
            f"media-session {PACKAGE}/media-session/", 1
        )
        return len(sessions) == 1 or "active=false" in sessions[1]

    def assert_service():
        sessions = adb("shell", "dumpsys", "media_session")
        owned = sessions.split(f"media-session {PACKAGE}/media-session/", 1)
        assert len(owned) == 2 and "active=true" in owned[1], sessions
        assert "state=PLAYING" in owned[1] or "state=3," in owned[1], sessions
        assert foreground_service(), "BPlayer foreground service missing"
        power = adb("shell", "dumpsys", "power")
        assert re.search(r"PARTIAL_WAKE_LOCK.*audioservice.AudioService.*ACQ=", power), power

    def advancing(seconds):
        before = state()
        assert before["playing"], before
        started = time.monotonic()
        time.sleep(seconds)
        after = state()
        elapsed = time.monotonic() - started
        assert after["playing"] and not after["loading"], after
        delta = after["nativePositionMs"] - before["nativePositionMs"]
        assert elapsed * 850 <= delta <= (elapsed + 5) * 1000, (elapsed, before, after)
        print(f"Native position advanced {delta} ms over {elapsed:.2f}s", flush=True)
        return after

    audio = ThreadingHTTPServer(("127.0.0.1", 8766), AudioHandler)
    thread = threading.Thread(target=audio.serve_forever, daemon=True)
    thread.start()
    adb("forward", "tcp:8765", "tcp:8765")
    try:
        # Refuse a production build or a previous, partially completed probe.
        assert state()["track"] is None, "Restart the probe before each run"
        for source in ("local", "stream"):
            adb("shell", "input", "keyevent", "KEYCODE_WAKEUP")
            adb("shell", "wm", "dismiss-keyguard")
            adb("shell", "am", "start", "-n", f"{PACKAGE}/.MainActivity")
            state(source)
            wait_for(lambda value: value["playing"] and not value["loading"])
            advancing(10)
            assert_service()
            dispatch("pause")
            paused = wait_for(lambda value: not value["playing"])
            time.sleep(2)
            assert abs(state()["nativePositionMs"] - paused["nativePositionMs"]) < 500
            dispatch("play")
            wait_for(lambda value: value["playing"])
            dispatch("fast-forward")
            wait_for(lambda value: value["nativePositionMs"] > paused["nativePositionMs"] + 25000)
            dispatch("next")
            wait_for(lambda value: value["track"] == f"{source}-1" and value["playing"])
            dispatch("fast-forward")
            wait_for(lambda value: value["nativePositionMs"] > 25000)
            # Previous restarts the current chapter after its first 3 seconds.
            dispatch("previous")
            wait_for(lambda value: value["track"] == f"{source}-1"
                     and value["nativePositionMs"] < 10000 and value["playing"])
            adb("shell", "input", "keyevent", "KEYCODE_HOME")
            advancing(15)
            adb("shell", "input", "keyevent", "KEYCODE_SLEEP")
            wait_for_android(
                lambda: "mWakefulness=Asleep" in adb("shell", "dumpsys", "power"),
                "entering sleep",
            )
            sent = AudioHandler.bytes_sent
            advancing(args.screen_off_seconds)
            assert "mWakefulness=Asleep" in adb("shell", "dumpsys", "power")
            assert_service()
            if source == "stream":
                assert AudioHandler.bytes_sent - sent > BYTE_RATE * 60
                wifi = adb("shell", "dumpsys", "wifi")
                assert re.search(
                    r"Locks held:\s+WifiLock\{BPlayer:streaming\b", wifi
                ), "Streaming Wi-Fi lock missing"
            print(f"PASS {source}: OS controls, background, screen-off", flush=True)

        adb("shell", "input", "keyevent", "KEYCODE_WAKEUP")
        adb("shell", "wm", "dismiss-keyguard")
        adb("shell", "am", "start", "-n", f"{PACKAGE}/.MainActivity")
        pid = adb("shell", "pidof", PACKAGE).strip()
        # Removing this exact app task invokes task removal, not force-stop.
        remove_task()
        advancing(60)
        assert task_absent(), "BPlayer task returned during headless playback"
        assert_service()
        dispatch("pause")
        wait_for(lambda value: not value["playing"])
        dispatch("play")
        wait_for(lambda value: value["playing"])
        advancing(10)
        assert task_absent(), "BPlayer task returned after headless OS controls"
        adb("shell", "am", "start", "-n", f"{PACKAGE}/.MainActivity")
        assert adb("shell", "pidof", PACKAGE).strip() == pid
        advancing(10)
        print("PASS task removal, headless OS controls, UI reattachment", flush=True)

        dispatch("stop")
        wait_for(lambda value: not value["playing"])
        wait_for_android(media_session_inactive, "deactivating the media session")
        wait_for_android(
            lambda: "WifiLock{BPlayer:streaming" not in adb("shell", "dumpsys", "wifi"),
            "releasing streaming network protection",
        )
        # With stopForegroundOnPause=false, the bound UI retains the native
        # service until Activity detach disconnects audio_service's browser.
        remove_task()
        wait_for_android(
            lambda: not foreground_service(),
            "releasing the stopped, unbound service",
        )
        assert not re.search(
            r"PARTIAL_WAKE_LOCK.*audioservice.AudioService.*ACQ=",
            adb("shell", "dumpsys", "power"),
        )
        adb("shell", "am", "start", "-n", f"{PACKAGE}/.MainActivity")
        wait_for_probe()
        state("local")
        wait_for(lambda value: value["playing"])
        adb("shell", "am", "force-stop", PACKAGE)
        time.sleep(2)
        processes = subprocess.run(
            [args.adb, "-s", args.serial, "shell", "pidof", PACKAGE],
            capture_output=True, text=True, timeout=10,
        )
        assert processes.returncode == 1 and not processes.stdout.strip()
        assert not foreground_service()
        print("PASS Stop plus UI closure releases protection; Force stop terminates playback", flush=True)
    finally:
        adb("shell", "input", "keyevent", "KEYCODE_WAKEUP")
        adb("shell", "wm", "dismiss-keyguard")
        adb("forward", "--remove", "tcp:8765")
        audio.shutdown()
        audio.server_close()
        thread.join(timeout=5)


if __name__ == "__main__":
    main()
