"""OBS de mentira: o suficiente do obs-websocket v5 para testar o cliente."""
import base64, hashlib, json, socket, struct
srv = socket.socket(); srv.bind(("127.0.0.1", 0)); srv.listen(1)
print(srv.getsockname()[1], flush=True)
c, _ = srv.accept(); f = c.makefile("rb")
key = ""
while (l := f.readline().strip()):
    if l.lower().startswith(b"sec-websocket-key:"): key = l.split(b":", 1)[1].strip().decode()
acc = base64.b64encode(hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()).decode()
c.sendall(f"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: {acc}\r\n\r\n".encode())
def send(op, d):
    b = json.dumps({"op": op, "d": d}).encode()
    c.sendall(b"\x81" + (bytes([len(b)]) if len(b) < 126 else b"\x7e" + struct.pack(">H", len(b))) + b)
send(0, {"obsWebSocketVersion": "5.5.0", "rpcVersion": 1})
rec = False
while (h := f.read(2)) and len(h) == 2:
    n = h[1] & 127
    if n == 126: n = struct.unpack(">H", f.read(2))[0]
    m = f.read(4); p = bytes(b ^ m[i % 4] for i, b in enumerate(f.read(n)))
    if h[0] & 15 == 8: break
    if h[0] & 15 != 1: continue
    o = json.loads(p)
    if o["op"] == 1: send(2, {"negotiatedRpcVersion": 1}); continue
    r = o["d"]; t = r["requestType"]; ok = True; data = {}
    if t == "GetSceneList": data = {"currentProgramSceneName": "Tela", "scenes": [{"sceneName": "Fim"}, {"sceneName": "Tela"}]}
    elif t == "GetSpecialInputs": data = {"mic1": "Mic/Aux"}
    elif t == "GetInputMute": data = {"inputMuted": True}
    elif t == "ToggleRecord": rec = not rec; send(5, {"eventType": "RecordStateChanged", "eventData": {"outputActive": rec, "outputState": "x"}})
    elif t == "SetCurrentProgramScene": send(5, {"eventType": "CurrentProgramSceneChanged", "eventData": {"sceneName": r["requestData"]["sceneName"]}})
    elif t == "SaveReplayBuffer": ok = False
    send(7, {"requestType": t, "requestId": r["requestId"], "requestStatus": {"result": ok, "code": 100 if ok else 604}, "responseData": data})
