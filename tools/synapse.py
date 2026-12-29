"""Ephemeral loopback homeserver. Run with a Python environment containing matrix-synapse."""
import os, pathlib, secrets, subprocess, sys, tempfile, time
import requests, yaml
import rtc_fixture

binary = pathlib.Path(sys.argv[1]).resolve()
app = pathlib.Path(sys.argv[2]).resolve() if len(sys.argv) > 2 else None
port = 18447
base = f"http://127.0.0.1:{port}"
api = base + "/_matrix/client/v3/"
start = [sys.executable, "-m", "synapse.app.homeserver", "-c", "homeserver.yaml"]
with tempfile.TemporaryDirectory() as tmp:
    os.chdir(tmp)
    subprocess.run(start + ["--server-name", "localhost", "--generate-config", "--report-stats=no"], check=True)
    file = pathlib.Path("homeserver.yaml")
    config = yaml.safe_load(file.read_text())
    rtc = rtc_fixture.start(config, sticky=os.environ.get("RTC_STICKY") == "1")
    config.update(listeners=[dict(type="http", port=port, bind_addresses=["127.0.0.1"],
                                  resources=[dict(names=["client"])])],
                  # The loopback checks sign several disposable devices in from one address.
                  rc_login=dict(address=dict(per_second=1, burst_count=12)),
                  room_list_publication_rules=[dict(action="allow", user_id="@*:localhost")],
                  federation_domain_whitelist=[], rc_message=dict(per_second=100, burst_count=200),
                  trusted_key_servers=[], suppress_key_server_warning=True)
    file.write_text(yaml.safe_dump(config))
    server = subprocess.Popen(start)
    try:
        for i in range(100):
            if server.poll() is not None:
                raise RuntimeError("Synapse could not start")
            try:
                if requests.get(api + "login", timeout=1).ok:
                    break
            except requests.ConnectionError:
                time.sleep(.1)
        password = secrets.token_hex(18)
        def user(name):
            subprocess.run([str(pathlib.Path(sys.executable).parent / "register_new_matrix_user"),
                            "-u", name, "-p", password, "--no-admin", "-c", str(file), base], check=True)
            result = requests.post(api + "login", json=dict(type="m.login.password", user=name, password=password))
            return {"Authorization": "Bearer " + result.json()["access_token"]}
        a, b = user("anna"), user("ben")
        def call(url, body, headers=a, method="POST"):
            r = requests.request(method, api + url, json=body, headers=headers, timeout=10)
            r.raise_for_status()
            return r.json()
        import struct, zlib
        def chunk(name, data):
            return struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name + data))
        png = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">2I5B", 96, 96, 8, 2, 0, 0, 0))
               + chunk(b"IDAT", zlib.compress((b"\x00" + b"\x38\xaa\x88"*96)*96)) + chunk(b"IEND", b""))
        pathlib.Path("sample.png").write_bytes(png)
        avatar = requests.post(base + "/_matrix/media/v3/upload", data=png,
                               headers={**a, "Content-Type":"image/png"}).json()["content_uri"]
        call("profile/@anna:localhost/avatar_url", {"avatar_url": avatar}, method="PUT")
        call("profile/@anna:localhost/displayname", {"displayname": "Anna Smith"}, method="PUT")
        room = call("createRoom", dict(name="Private", invite=["@ben:localhost"],
                    initial_state=[dict(type="m.room.encryption", state_key="",
                                        content=dict(algorithm="m.megolm.v1.aes-sha2"))]))["room_id"]
        call(f"rooms/{room}/join", {}, b)
        park = call("createRoom", dict(name="Park", room_alias_name="park", visibility="public", preset="public_chat"), b)["room_id"]
        voice_space = call("createRoom", dict(name="Voice", invite=["@anna:localhost"],
                           creation_content={"type": "m.space"}), b)["room_id"]
        call(f"rooms/{voice_space}/join", {}, a)
        history = call("createRoom", dict(name="History"))["room_id"]
        space = call("createRoom", dict(name="Studio", visibility="public", preset="public_chat", creation_content={"type": "m.space"}))["room_id"]
        call(f"rooms/{space}/state/m.room.avatar", {"url": avatar}, method="PUT")
        sub = call("createRoom", dict(name="Projects", creation_content={"type": "m.space"}))["room_id"]
        deep = call("createRoom", dict(name="Archive", creation_content={"type": "m.space"}))["room_id"]
        for parent, child in [(space, sub), (sub, deep), (deep, history)]:
            call(f"rooms/{parent}/state/m.space.child/{child}", {"via":["localhost"]}, method="PUT")
        for n in range(65):
            call(f"rooms/{history}/send/m.room.message/{n}", dict(msgtype="m.text", body=str(n)), method="PUT")
        # Ben publishes presence. Anna uses Sliding Sync alone.
        call("presence/@ben:localhost/status", {"presence": "online"}, b, method="PUT")
        subprocess.run([binary], check=True, timeout=90,
                       env=dict(os.environ, TEST_PASSWORD=password, TEST_ROOM=room, TEST_HISTORY=history, TEST_PARK=park,
                                TEST_VOICE_SPACE=voice_space))
        rtc_fixture.check(rtc, api, b)
        events = requests.get(api + f"rooms/{room}/messages?dir=b&limit=20", headers=a).json()["chunk"]
        assert any(e["type"]=="m.room.encrypted" for e in events)
        assert not any(e["type"]=="m.room.message" for e in events)
        print("PASS server saw ciphertext")
        if app:
            with tempfile.TemporaryDirectory(dir="/tmp") as scratch:
                subprocess.run([app, "--sync-benchmark"], check=True, timeout=100,
                               env=dict(os.environ, TEST_PASSWORD=password, TEST_ROOM=room,
                                        TEST_HISTORY=history, APP_SNAPSHOT=scratch))
                if os.environ.get("KEEP_SECURITY_SHOT") == "1":
                    dest = pathlib.Path(tempfile.mkdtemp(prefix="Lattice-security.", dir="/tmp")) / "security.png"
                    dest.write_bytes((pathlib.Path(scratch) / "security.png").read_bytes())
                    print("Saved", dest)
    finally:
        rtc.shutdown()
        rtc.server_close()
        server.terminate()
        server.wait(timeout=15)
