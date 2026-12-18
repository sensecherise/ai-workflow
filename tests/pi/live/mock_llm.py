"""Scripted OpenAI-compatible chat-completions server for Pi live checks without a real model.
Every request body is logged to $LOG_DIR/NNN.json. The 'brain' is deterministic:
- last message is a tool result  -> final text 'REPORT: <tool output>'
- last user text holds 'MOCK-BASH: <cmd>' (first such line not yet run in this conversation) -> a bash tool call
- last user text holds 'MOCK-ASK' -> final text 'QUESTION: ...'
- otherwise -> final text 'ACK: <first 80 chars of last user text>'
"""
import json, os, sys, time, itertools
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
LOG = os.environ["LOG_DIR"]; os.makedirs(LOG, exist_ok=True)
counter = itertools.count(1)

def text_of(m):
    c = m.get("content")
    if isinstance(c, list):
        return "\n".join(p.get("text", "") for p in c if isinstance(p, dict))
    return c or ""

def brain(body):
    msgs = body["messages"]
    last = msgs[-1]
    if last["role"] == "tool":
        return ("text", "REPORT: " + text_of(last)[:2000])
    users = [m for m in msgs if m["role"] == "user"]
    t = text_of(users[-1]) if users else ""
    done = {tc["function"]["arguments"] for m in msgs if m["role"] == "assistant" for tc in (m.get("tool_calls") or [])}
    for line in t.splitlines():
        if line.startswith("MOCK-BASH: "):
            args = json.dumps({"command": line[len("MOCK-BASH: "):]})
            if args not in done:
                return ("tool", args)
    if "MOCK-ASK" in t:
        return ("text", "QUESTION: option A or option B? I recommend A. Note: docs/work/x/notes/q.md")
    return ("text", "ACK: " + t.strip()[:80].replace("\n", " "))

class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        self.send_response(200); self.send_header("content-type", "application/json"); self.end_headers()
        self.wfile.write(b'{"data":[{"id":"stage-model"},{"id":"orch-model"}]}')
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["content-length"])))
        n = next(counter)
        kind, payload = brain(body)
        with open(os.path.join(LOG, f"{n:03d}.json"), "w") as f:
            json.dump({"path": self.path, "body": body, "reply": [kind, payload]}, f, indent=1)
        self.send_response(200); self.send_header("content-type", "text/event-stream"); self.end_headers()
        base = {"id": f"c{n}", "object": "chat.completion.chunk", "created": int(time.time()), "model": body.get("model")}
        def send(delta, finish=None, usage=None):
            ch = dict(base, choices=[{"index": 0, "delta": delta, "finish_reason": finish}])
            if usage: ch["usage"] = usage
            self.wfile.write(b"data: " + json.dumps(ch).encode() + b"\n\n"); self.wfile.flush()
        if kind == "text":
            send({"role": "assistant", "content": payload})
            send({}, "stop")
        else:
            send({"role": "assistant", "tool_calls": [{"index": 0, "id": f"call_{n}", "type": "function", "function": {"name": "bash", "arguments": payload}}]})
            send({}, "tool_calls")
        send({}, None, {"prompt_tokens": 10, "completion_tokens": 5, "total_tokens": 15})
        self.wfile.write(b"data: [DONE]\n\n"); self.wfile.flush()

ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
