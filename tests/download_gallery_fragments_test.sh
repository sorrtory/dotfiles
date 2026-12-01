#!/usr/bin/env bash
set -euo pipefail
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
gallery_dl=${GALLERY_DL_BIN:-$(command -v gallery-dl || true)}
[[ -x $gallery_dl ]] || { printf 'FAIL: gallery-dl must be on PATH or set GALLERY_DL_BIN\n' >&2; exit 1; }

# Exercise Pinterest's real embedded yt-dlp download path against a local HLS
# server. Generate media here so no downloaded fixtures or network are needed.
python3 - "$repo" "$(readlink -f -- "$gallery_dl")" <<'PY'
import http.server
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import threading

repo, gallery_dl = map(Path, sys.argv[1:])


def check(condition, message, result=None):
    if not condition:
        if result is not None:
            print(result.stdout, file=sys.stderr)
        raise AssertionError(message)


with tempfile.TemporaryDirectory(prefix="download-hls-") as temporary:
    root = Path(temporary)
    media = root / "media"
    media.mkdir()
    for kind, source, codec in (
        ("audio", "sine=frequency=1000:duration=5", ["-c:a", "aac"]),
        ("video", "color=size=16x16:rate=1:duration=5", ["-c:v", "libx264", "-g", "1"]),
    ):
        subprocess.run([
            "ffmpeg", "-hide_banner", "-loglevel", "error", "-f", "lavfi", "-i", source,
            *codec, "-f", "hls", "-hls_time", "1", "-hls_list_size", "0",
            "-hls_segment_type", "fmp4",
            "-hls_fmp4_init_filename", f"{kind}-init.mp4",
            "-hls_segment_filename", str(media / f"{kind}-%d.m4s"),
            str(media / f"{kind}.m3u8"),
        ], check=True)
    (media / "master.m3u8").write_text(
        '#EXTM3U\n'
        '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio1",NAME="1",DEFAULT=YES,'
        'AUTOSELECT=YES,URI="audio.m3u8"\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=64000,CODECS="avc1.42c00a,mp4a.40.2",'
        'RESOLUTION=16x16,AUDIO="audio1"\nvideo.m3u8\n'
    )

    extractors = root / "extractors"
    extractors.mkdir()
    (extractors / "fixture.py").write_text('''
from gallery_dl.extractor.common import Extractor, Message

class FixtureExtractor(Extractor):
    category = "fixture"
    subcategory = "test"
    pattern = r"fixture:(\\d+)"
    directory_fmt = ("fixture",)
    filename_fmt = "pinterest_1107392995899699249_5481178096960867278.{extension}"

    def items(self):
        data = {"extension": "mp4", "_ytdl_manifest": "hls"}
        yield Message.Directory, "", data
        yield Message.Url, "ytdl:http://127.0.0.1:" + self.groups[0] + "/master.m3u8", data
''')
    (root / "bin").mkdir()
    (root / "bin" / "gallery-dl").symlink_to(gallery_dl)
    state = {"mode": "transient", "fault_requests": 0, "requests": []}

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            state["requests"].append(self.path)
            path = media / self.path.lstrip("/")
            if not path.is_file():
                self.send_error(404)
                return
            data = path.read_bytes()
            if self.path == "/audio-3.m4s":
                state["fault_requests"] += 1
                if state["mode"] == "persistent":
                    self.send_error(404)
                    return
                if state["mode"] == "transient" and state["fault_requests"] == 1:
                    self.send_error(404)
                    return
                if state["mode"] == "truncated" and state["fault_requests"] == 1:
                    # Enough bytes to create a .part-Frag4.part on disk before
                    # the connection drops, reproducing the reported residue.
                    self.send_response(200)
                    self.send_header("Content-Length", str(len(data)))
                    self.end_headers()
                    self.wfile.write(data[:2048])
                    self.close_connection = True
                    return
            start = 0
            if byte_range := self.headers.get("Range"):
                start = int(byte_range.removeprefix("bytes=").split("-", 1)[0])
                self.send_response(206)
                self.send_header("Content-Range", f"bytes {start}-{len(data)-1}/{len(data)}")
            else:
                self.send_response(200)
            self.send_header("Content-Length", str(len(data) - start))
            self.end_headers()
            self.wfile.write(data[start:])

        def log_message(self, *_):
            pass

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    environment = dict(os.environ, PROXY="", HOME=str(root / "home"),
                       PATH=str(root / "bin") + os.pathsep + os.environ["PATH"])
    command = ([os.environ["DOWNLOAD_BIN"]] if os.environ.get("DOWNLOAD_BIN")
               else ["bash", str(repo / "scripts/bin/download.sh")]) + [
        "--using", "gallery-dl",
        f"fixture:{server.server_port}", "--", "--config-ignore", "-X", str(extractors),
        # Keep the wrapper's fragment policy and yt-dlp's HTTP retries. Only
        # disable gallery-dl's outer retries to bound the permanent failure.
        "-o", "retries=0",
    ]
    filename = "pinterest_1107392995899699249_5481178096960867278.mp4"

    def run(destination):
        destination.mkdir(exist_ok=True)
        return subprocess.run(command, cwd=destination, env=environment,
                              text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              timeout=30)

    def check_complete(destination):
        result = subprocess.run([
            "ffprobe", "-v", "error", "-show_entries", "stream=codec_type,duration",
            "-of", "json", str(destination / filename),
        ], check=True, text=True, stdout=subprocess.PIPE)
        streams = json.loads(result.stdout)["streams"]
        for kind in ("audio", "video"):
            check(any(stream["codec_type"] == kind and float(stream["duration"]) >= 4.9
                      for stream in streams), f"final {kind} stream is missing or truncated", result)
        # Container duration includes timestamp gaps. Decode the audio too:
        # silently skipping a segment can still leave a nominal five seconds.
        decoded = subprocess.run([
            "ffmpeg", "-v", "error", "-i", str(destination / filename),
            "-map", "0:a:0", "-f", "s16le", "-ac", "1", "-ar", "8000", "pipe:1",
        ], check=True, stdout=subprocess.PIPE)
        check(len(decoded.stdout) >= 4.9 * 8000 * 2, "final audio contains missing segments")
        check(not any(".part" in path.name or path.suffix == ".ytdl"
                      for path in destination.iterdir()), "successful download left fragments behind")

    try:
        transient = root / "transient"
        result = run(transient)
        check(state["fault_requests"] >= 1, "fixture was skipped", result)
        check(result.returncode == 0, "transient fragment failure should recover", result)
        check(state["fault_requests"] >= 2, "failed fragment was never retried", result)
        check_complete(transient)

        state.update(mode="truncated", fault_requests=0, requests=[])
        truncated = root / "truncated"
        result = run(truncated)
        check(result.returncode == 0, "interrupted fragment transfer should recover", result)
        check(state["fault_requests"] >= 2, "interrupted transfer was never retried", result)
        check_complete(truncated)

        state.update(mode="persistent", fault_requests=0, requests=[])
        persistent = root / "persistent"
        result = run(persistent)
        check(state["fault_requests"] >= 1, "persistent fixture was skipped", result)
        check(result.returncode != 0, "missing fragment must report failure", result)
        check(not (persistent / filename).exists(), "failed download published an incomplete MP4", result)
        check(any(path.name.endswith(".part") and path.stat().st_size > 0
                  for path in persistent.iterdir()), "failed download lost resumable media", result)
        check(any(path.suffix == ".ytdl" for path in persistent.iterdir()),
              "failed download lost its fragment checkpoint", result)

        state.update(mode="healthy", fault_requests=0, requests=[])
        result = run(persistent)
        check(result.returncode == 0, "rerun should resume the failed download", result)
        check(state["fault_requests"] >= 1, "rerun skipped the missing fragment", result)
        check(not any(path.startswith("/video-") for path in state["requests"]),
              "rerun downloaded the already completed video stream again", result)
        check_complete(persistent)
    finally:
        server.shutdown()
        server.server_close()
        thread.join()

print("download gallery fragment tests passed")
PY
