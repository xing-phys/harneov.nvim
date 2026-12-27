"""Small offline app-server double for Neovim integration tests."""
import json
import os
import sys
import time

thread = "thread-" + str(os.getpid())
turn = 0
initialized = False


def emit(**message):
    print(json.dumps(message, ensure_ascii=False), flush=True)


def event(method, **params):
    emit(method=method, params=dict(threadId=thread, **params))


def done(status):
    event("turn/completed", turn={"id": str(turn), "status": status})


def answer(text):
    item = dict(type="agentMessage", id="a" + str(turn), text=text)
    event("item/completed", turnId=str(turn), item=item)
    done("completed")


sample = r"""**Damped oscillator** · α

For $t>0$ and \(\gamma>0\), the envelope decays.

\[
x(t)=A e^{-\gamma t}\cos(\omega t)
\]

$$
\int_0^\infty e^{-t}\,dt = 1
$$

![Oscillation](oscillation.png)

```latex
$literal$ \(example\)
![example](oscillation.png)
```
"""

for line in sys.stdin:
    msg = json.loads(line)
    method = msg.get("method")
    p = msg.get("params", {})
    if method == "initialize":
        assert p["clientInfo"]["name"]
        emit(id=msg["id"], result={"userAgent": "test"})
    elif method == "initialized":
        initialized = True
    elif method == "thread/start":
        assert initialized and os.path.samefile(os.getcwd(), p["cwd"])
        emit(id=msg["id"], result={"thread": {"id": thread}})
    elif method == "turn/start":
        assert p["threadId"] == thread
        prompt = p["input"][0]["text"]
        turn += 1
        if prompt == "error":
            emit(id=msg["id"], error={"code": -32602, "message": "Test rejection"})
            continue
        emit(id=msg["id"], result={"turn": {"id": str(turn), "status": "inProgress"}})
        if prompt == "wait":
            continue
        if prompt == "approval":
            emit(id=1, method="item/commandExecution/requestApproval",
                 params=dict(threadId=thread, itemId="cmd", command="echo example"))
            continue
        if prompt == "crash":
            sys.exit(7)
        if prompt == "Show a damped oscillator and a definite integral.":
            event("item/agentMessage/delta", turnId=str(turn), itemId="a"+str(turn), delta=sample[:78])
            time.sleep(0.15)
            answer(sample)
        else:
            event("item/agentMessage/delta", turnId="stale", itemId="old", delta="WRONG")
            raw = json.dumps(dict(method="item/agentMessage/delta", params=dict(
                threadId=thread, turnId=str(turn), itemId="a"+str(turn), delta="π draft")),
                ensure_ascii=False).encode()
            idx = raw.index("π".encode()) + 1
            sys.stdout.buffer.write(raw[:idx])
            sys.stdout.buffer.flush()
            time.sleep(0.02)
            sys.stdout.buffer.write(raw[idx:]+b"\n")
            sys.stdout.buffer.flush()
            time.sleep(0.2)
            answer("π final " + str(turn) + " " + prompt)
    elif method == "turn/interrupt":
        assert p == {"turnId": str(turn), "threadId": thread}
        emit(id=msg["id"], result={})
        done("interrupted")
    elif msg.get("id") == 1 and "result" in msg:
        answer("Decision: " + msg["result"]["decision"])
    else:
        raise ValueError(msg)
