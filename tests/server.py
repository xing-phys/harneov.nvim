"""Small offline app-server double for Neovim integration tests."""
import json
import os
import sys
import time

thread = None
turn = 0
initialized = False
passage_policy = False


def emit(**message):
    print(json.dumps(message, ensure_ascii=False), flush=True)


def event(method, **params):
    emit(method=method, params=dict(threadId=thread, **params))


def done(status):
    event("turn/completed", turn={"id": str(turn), "status": status})


def answer(text):
    item = dict(type="agentMessage", id="a" + str(turn), text=text)
    saved[thread]["items"].append(item)
    event("item/completed", turnId=str(turn), item=item)
    event("thread/tokenUsage/updated", turnId=str(turn), tokenUsage={
        "modelContextWindow": 10000, "last": {"totalTokens": 2800},
        "total": {"totalTokens": 34567}})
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

def model(name, levels):
    return dict(model=name, id=name, defaultReasoningEffort=levels[0], displayName=name,
                supportedReasoningEfforts=[{"reasoningEffort": e, "description": "Test " + e} for e in levels])


def user(text):
    return dict(type="userMessage", content=[{"type": "text", "text": text}])


def record(key, name, items, mode="paginated"):
    return dict(id=key, cwd=os.getcwd(), name=name, updatedAt=1735689600, source="cli",
                historyMode=mode, items=items, model="demo-alpha", reasoningEffort="high")


def metadata(row):
    return {k: v for k, v in row.items() if k != "items"}


def opened(row):
    info = metadata(row)
    if row["historyMode"] == "legacy":
        info["turns"] = [{"items": row["items"]}]
    return dict(thread=info, model=row["model"], reasoningEffort=row["reasoningEffort"],
                approvalPolicy="on-request", sandbox={"type": "workspaceWrite", "writableRoots": []})


saved = {
    "cli-plot": record("cli-plot", "Oscillator discussion", [
        user("Explain damping."), dict(type="commandExecution", aggregatedOutput="OMIT LOG"),
        dict(type="agentMessage", text=sample)]),
    "old": record("old", "Early notes", [user("Earlier question"),
                                         dict(type="agentMessage", text="Earlier answer")], "legacy"),
}
if os.getenv("CODEX_MATH_TEST_ERRORS"):
    saved["broken"] = record("broken", "History error", [])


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
        thread = "thread-%s-%s" % (os.getpid(), len(saved))
        saved[thread] = record(thread, "New conversation", [])
        saved[thread]["source"] = "vscode"
        passage_policy = False
        emit(id=msg["id"], result=opened(saved[thread]))
    elif method == "model/list":
        if p.get("cursor") == "more":
            emit(id=msg["id"], result={"data": [model("demo-beta", ["low", "medium"])]})
        else:
            emit(id=msg["id"], result={"data": [model("demo-alpha", ["low", "high"])],
                                        "nextCursor": "more"})
    elif method == "thread/list":
        assert p["cwd"] == os.getcwd() and "cli" in p["sourceKinds"]
        assert p["currentAccountOnly"]
        entries = [metadata(r) for r in saved.values()]
        if p.get("cursor") == "older":
            emit(id=msg["id"], result={"data": entries[1:]})
        else:
            emit(id=msg["id"], result={"data": entries[:1], "nextCursor": "older"})
    elif method == "thread/resume":
        key = p["threadId"]
        assert p["excludeTurns"] == (saved[key]["historyMode"] == "paginated")
        if key != "broken":
            thread = key
            passage_policy = False
        emit(id=msg["id"], result=opened(saved[key]))
    elif method == "thread/items/list":
        key = p["threadId"]
        assert p["sortDirection"] == "asc"
        if key == "broken":
            emit(id=msg["id"], error={"code": -1, "message": "History unavailable"})
            continue
        rows = [{"item": i, "turnId": "t"} for i in saved[key]["items"]]
        if len(rows) <= 1 or p.get("cursor"):
            emit(id=msg["id"], result={"data": rows[1:] if p.get("cursor") else rows})
        else:
            emit(id=msg["id"], result={"data": rows[:1], "nextCursor": "page2"})
    elif method == "thread/unsubscribe":
        assert p["threadId"] != thread
        emit(id=msg["id"], result={"status": "unsubscribed"})
    elif method == "turn/start":
        assert p["threadId"] == thread
        prompt = p["input"][0]["text"]
        info = saved[thread]
        info["items"].append(user(prompt))
        if info["name"] == "New conversation":
            info["name"] = prompt[:64]
        info["model"] = p.get("model", info["model"])
        info["reasoningEffort"] = p.get("effort", info["reasoningEffort"])
        turn += 1
        if prompt == "settings":
            emit(id=msg["id"], result={"turn": {"id": str(turn)}})
            answer(p["model"] + " / " + p["effort"])
            continue
        if prompt == "error":
            emit(id=msg["id"], error={"code": -32602, "message": "Test rejection"})
            continue
        emit(id=msg["id"], result={"turn": {"id": str(turn), "status": "inProgress"}})
        if prompt.startswith("Act as a scientific manuscript editor."):
            assert p["sandboxPolicy"] == {"type": "readOnly", "networkAccess": False}
            assert p["approvalPolicy"] == "never"
            passage_policy = True
            quote = json.loads(prompt.split("Selected manuscript (JSON): ")[1].split("\n")[0])
            instruction = prompt.split("Author's request:\n")[1]
            if not p.get("outputSchema"):
                answer("Discussing " + quote["filetype"] + ": " + quote["text"])
                continue
            assert p["outputSchema"]["required"] == ["replacement"]
            event("item/agentMessage/delta", turnId=str(turn), itemId="a"+str(turn), delta='{"replacement":')
            if instruction == "wait":
                continue
            if instruction == "invalid":
                answer("This is not a replacement.")
                continue
            time.sleep(0.12)
            replacement = quote["text"].replace("very important", "essential")
            if instruction.startswith("use "):
                replacement = instruction[4:]
            answer(json.dumps({"replacement": replacement}))
            continue
        if passage_policy:
            assert p["sandboxPolicy"]["type"] == "workspaceWrite"
            assert p["approvalPolicy"] == "on-request" and "outputSchema" not in p
            passage_policy = False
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
