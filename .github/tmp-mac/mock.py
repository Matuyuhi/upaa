"""A stand-in for the Claude API on localhost: answers each turn from a script, so the real Claude Code can be watched
without an account. Turn N of the main conversation is chosen by how many assistant messages it already has."""
import json, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
LONG = "Remove the old build output and every cache folder of this checkout, then build the release app again from the start and copy it to the place where the installed one is, asking before it replaces anything 日本語の長い説明もここに続く"
def tool(name, **inp): return [{"type":"tool_use","name":name,"input":inp}]
STEPS = [
  [{"type":"text","text":"Working on it."}] + tool("Bash", command="sleep 6; echo quiet", description="Wait quietly"),
  tool("Bash", command="touch /tmp/cc-perm-test && rm -rf /tmp/cc-perm-test /tmp/cc-perm-cache-folder-with-a-long-name /tmp/cc-perm-another-cache-folder-with-a-long-name && echo " + "very-long-word "*150, description=LONG),
  tool("AskUserQuestion", questions=[{"question":"Which color do you want for the very long question that goes on and on so that the line in the header has to be cut somewhere before the end of the window?","header":"Color","multiSelect":False,"options":[{"label":"Red","description":"r"},{"label":"Blue","description":"b"}]}]),
  [{"type":"text","text":"All done."}],
]
class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def do_HEAD(self): self.send_response(200); self.send_header("content-length","0"); self.end_headers()
    def do_GET(self):
        b=b"{}"; self.send_response(200); self.send_header("content-type","application/json"); self.send_header("content-length",str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers.get("content-length",0))) or b"{}")
        with open(sys.argv[2],"a") as f: f.write(json.dumps({"path":self.path,"tools":[t.get("name") for t in body.get("tools",[])],"n":len(body.get("messages",[])),"model":body.get("model"),"stream":body.get("stream")})+"\n")
        if "count_tokens" in self.path: return self.send_json({"input_tokens":10})
        if "/v1/messages" not in self.path: return self.send_json({})
        main = any(t.get("name")=="Bash" for t in body.get("tools",[]))
        turn = sum(m["role"]=="assistant" for m in body.get("messages",[]))
        content = STEPS[min(turn,len(STEPS)-1)] if main else [{"type":"text","text":'{"title":"Mock session","isNewTopic":true}'}]
        content = [dict(c, id=f"toolu_{int(time.time()*1e6)}{i}") if c["type"]=="tool_use" else c for i,c in enumerate(content)]
        stop = "tool_use" if any(c["type"]=="tool_use" for c in content) else "end_turn"
        msg = {"id":f"msg_{int(time.time()*1e6)}","type":"message","role":"assistant","model":body.get("model","m"),"content":[],"stop_reason":None,"stop_sequence":None,"usage":{"input_tokens":10,"output_tokens":1}}
        if not body.get("stream"): return self.send_json(dict(msg, content=content, stop_reason=stop))
        self.send_response(200); self.send_header("content-type","text/event-stream"); self.send_header("connection","close"); self.end_headers()
        def ev(t, **d): self.wfile.write(f"event: {t}\ndata: {json.dumps(dict(type=t, **d))}\n\n".encode()); self.wfile.flush()
        ev("message_start", message=msg)
        if main: time.sleep(3)
        for i,c in enumerate(content):
            if c["type"]=="text":
                ev("content_block_start", index=i, content_block={"type":"text","text":""}); ev("content_block_delta", index=i, delta={"type":"text_delta","text":c["text"]})
            else:
                ev("content_block_start", index=i, content_block=dict(c, input={})); ev("content_block_delta", index=i, delta={"type":"input_json_delta","partial_json":json.dumps(c["input"])})
            ev("content_block_stop", index=i)
        ev("message_delta", delta={"stop_reason":stop,"stop_sequence":None}, usage={"output_tokens":5}); ev("message_stop"); self.close_connection = True
    def send_json(self,o):
        b=json.dumps(o).encode(); self.send_response(200); self.send_header("content-type","application/json"); self.send_header("content-length",str(len(b))); self.end_headers(); self.wfile.write(b)
ThreadingHTTPServer(("127.0.0.1",int(sys.argv[1])),H).serve_forever()
