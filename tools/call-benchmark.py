"""Receive a synthetic camera on loopback. No user account, webcam or microphone."""
import asyncio
import os
from pathlib import Path
import secrets
import shutil
import tempfile

from livekit import api, rtc

url = "ws://127.0.0.1:17880"
secret = secrets.token_hex(32)
binary = Path(os.environ.get("LATTICE_APP_DIR", Path.home() / "Applications")) / "Lattice.app/Contents/MacOS/Lattice"


def token(identity):
    grants = api.VideoGrants(room_join=True, room="benchmark", can_publish=identity == "fixture")
    return api.AccessToken("benchmark", secret).with_identity(identity).with_grants(grants).to_jwt()


async def exercise():
    room = rtc.Room()
    await room.connect(url, token("fixture"))
    try:
        width, height = 640, 360
        source = rtc.VideoSource(width, height)
        track = rtc.LocalVideoTrack.create_video_track("fixture", source)
        options = rtc.TrackPublishOptions(source=rtc.TrackSource.SOURCE_CAMERA)
        await room.local_participant.publish_track(track, options)
        with tempfile.TemporaryDirectory(dir="/tmp") as scratch:
            child = await asyncio.create_subprocess_exec(
                binary, "--call-benchmark",
                env=dict(os.environ, APP_SNAPSHOT=scratch, LATTICE_TEST_TOKEN=token("viewer")))
            try:
                async with asyncio.timeout(60):
                    i = 0
                    while child.returncode is None:
                        pixels = bytes((40, i % 256, 150, 255)) * (width * height)
                        source.capture_frame(rtc.VideoFrame(width, height, rtc.VideoBufferType.RGBA, pixels))
                        i += 4
                        await asyncio.sleep(1 / 15)
                if child.returncode != 0:
                    raise SystemExit(f"Benchmark failed ({child.returncode})")
            finally:
                if child.returncode is None:
                    child.kill()
                await child.wait()
    finally:
        await room.disconnect()


async def main():
    executable = os.environ.get("LIVEKIT_SERVER") or shutil.which("livekit-server")
    if not executable:
        raise SystemExit("Install livekit-server or set LIVEKIT_SERVER")
    config = """port: 17880
bind_addresses: ["127.0.0.1"]
rtc:
  node_ip: 127.0.0.1
  use_external_ip: false
  enable_loopback_candidate: true
  udp_port: 17882
  tcp_port: 17881
"""
    server = await asyncio.create_subprocess_exec(
        executable, "--config-body", config, env=dict(os.environ, LIVEKIT_KEYS="benchmark: " + secret))
    try:
        for _ in range(60):
            await asyncio.sleep(0.1)
            if server.returncode is not None:
                raise SystemExit("Could not start the loopback server")
            try:
                _, writer = await asyncio.open_connection("127.0.0.1", 17880)
                writer.close()
                await writer.wait_closed()
                break
            except OSError:
                continue
        else:
            raise SystemExit("Timed out waiting for the loopback server")
        await exercise()
    finally:
        if server.returncode is None:
            server.terminate()
        await server.wait()


if __name__ == "__main__":
    asyncio.run(main())
