"""A loopback MatrixRTC auth endpoint. No media or external SFU is involved."""
import http.server
import json
import pathlib
import secrets
import threading
import requests
import yaml


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if self.server.sticky:
            if (not self.path.endswith("/get_token") or body.get("slot_id") != "m.call#room"
                    or body.get("url") != "wss://sfu.invalid" or not body.get("member_id")):
                self.send_error(400)
                return
            self.server.room = body["room_id"]
            payload = b'{"jwt":"fixture"}'
        else:
            proof = body.get("openid_token", {})
            if (self.path != "/sfu/get" or "Authorization" in self.headers
                    or not proof.get("access_token") or proof.get("matrix_server_name") != "localhost"
                    or not body.get("device_id") or not body.get("room")):
                self.send_error(400)
                return
            self.server.room = body["room"]
            payload = b'{"url":"wss://sfu.invalid","jwt":"fixture"}'
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)


def start(config, sticky):
    service = http.server.HTTPServer(("127.0.0.1", 0), Handler)
    service.room = None
    service.sticky = sticky
    url = f"http://127.0.0.1:{service.server_port}"
    if sticky:
        # Synapse forwards /rtc/livekit/get_token to the local appservice.
        registration = dict(id="rtc", sender_localpart="rtc", url=None, as_token=secrets.token_hex(18),
                            hs_token=secrets.token_hex(18), namespaces={})
        registration["io.element.msc4512.proxy_prefix"] = "rtc/livekit"
        registration["io.element.msc4512.proxy_url"] = url
        pathlib.Path("rtc.yaml").write_text(yaml.safe_dump(registration))
        config.update(experimental_features=dict(msc4143_enabled=True, msc4354_enabled=True, msc4512_enabled=True),
                      app_service_config_files=["rtc.yaml"],
                      matrix_rtc=dict(advertise_msc4195_stable=True,
                                      transports=[dict(type="m.livekit", url="wss://sfu.invalid")]))
    else:
        config.update(experimental_features=dict(msc4143_enabled=True),
                      matrix_rtc=dict(transports=[dict(type="livekit", livekit_service_url=url)]))
    threading.Thread(target=service.serve_forever, daemon=True).start()
    return service


def check(service, api, headers):
    assert service.room, "No RTC token request received"
    result = requests.get(api + f"rooms/{service.room}/messages?dir=b&limit=50", headers=headers, timeout=5)
    result.raise_for_status()
    events = result.json()["chunk"]
    if service.sticky:
        members = [e["content"] for e in events if e["type"] == "m.rtc.member"]
        assert len(members) == 2 and members[0]["member"]["id"] == members[1]["member"]["id"]
        assert members[1]["member"]["membership"] == "join" and members[0]["member"]["membership"] == "leave"
    else:
        members = [e for e in events if e["type"] == "org.matrix.msc3401.call.member"]
        assert len(members) == 2 and members[0]["state_key"] == members[1]["state_key"]
        assert members[1]["content"]["application"] == "m.call" and members[0]["content"] == {}
    assert not any(e["type"] in ("m.call.invite", "m.rtc.notification", "org.matrix.msc4075.rtc.notification") for e in events)
    print("PASS voice join and leave publish only membership without ringing")
