"""Small offline app-server double for Neovim integration tests."""
import copy
import json
import os
import sys
import time

thread = None
turn = 0
initialized = False
passage_policy = set()
active = {}
sequence = 0


def emit(**message):
    print(json.dumps(message, ensure_ascii=False), flush=True)


def event(method, **params):
    emit(method=method, params=dict(threadId=thread, **params))


def done(status):
    active.pop(thread, None)
    event("turn/completed", turn={"id": str(turn), "status": status})


def answer(text):
    item = dict(type="agentMessage", id="a" + str(turn), text=text, turnId=str(turn))
    saved[thread]["items"].append(item)
    event("item/completed", turnId=str(turn), item=item)
    event("thread/tokenUsage/updated", turnId=str(turn), tokenUsage={
        "modelContextWindow": 10000, "last": {"totalTokens": 2800},
        "total": {"totalTokens": 34567}})
    done("completed")


sample = r"""## Damped oscillator · α

For $t>0$ and \(\gamma>0\), the **envelope** decays.

\[
x(t)=A e^{-\gamma t}\cos(\omega t)
\]

$$
\int_0^\infty e^{-t}\,dt = 1
$$

![Oscillation](oscillation.png)

### Parameters

| Quantity | Role |
| --- | --- |
| Amplitude | Initial scale |
| Damping | Envelope decay |

```mermaid
flowchart LR
  X[Initial state] --> Y[Time evolution]
  Y --> Z[Observable]
```

See the [local guide](README.md:1) or the note.[^1]

[^1]: This example uses a simulated Codex response.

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
    return {k: v for k, v in row.items() if k not in ("items", "inherited")}


def opened(row):
    info = metadata(row)
    if row["historyMode"] == "legacy":
        info["turns"] = [{"id": "legacy-1", "items": row["items"]}]
    return dict(thread=info, model=row["model"], reasoningEffort=row["reasoningEffort"],
                approvalPolicy="on-request", sandbox={"type": "workspaceWrite", "writableRoots": []})


saved = {
    "cli-plot": record("cli-plot", "Oscillator discussion", [
        user("Explain damping."), dict(type="commandExecution", aggregatedOutput="OMIT LOG"),
        dict(type="agentMessage", text=sample)]),
    "old": record("old", "Early notes", [user("Earlier question"),
                                         dict(type="agentMessage", text="Earlier answer")], "legacy"),
}
if os.getenv("HARNEOV_TEST_ERRORS"):
    locked = True
    saved["session-04499e"] = record("session-04499e", "Desktop chat", [])
    saved["broken"] = record("broken", "History error", [])


for line in sys.stdin:
    msg = json.loads(line)
    method = msg.get("method")
    p = msg.get("params", {})
    if p.get("threadId"):
        thread = p["threadId"]
        turn = active.get(thread)
    if method in ("turn/start", "thread/compact/start", "review/start"):
        sequence += 1
        turn = sequence
        active[thread] = turn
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
        assert p["historyMode"] == "paginated"
        emit(id=msg["id"], result=opened(saved[thread]))
    elif method == "thread/fork":
        assert p["threadId"] == thread
        old = thread
        thread = "fork-%d" % len(saved)
        saved[thread] = copy.deepcopy(saved[old])
        saved[thread].update(id=thread, forkedFromId=old, name="Fork of " + saved[old]["name"])
        saved[thread].pop("attachedToThreadId", None)
        if p.get("attachToSource"):
            assert saved[old]["historyMode"] == "paginated"
            saved[thread]["attachedToThreadId"] = old
        if p.get("lastTurnId") == "t1":
            saved[thread]["items"] = saved[thread]["items"][:2]
        elif "lastTurnId" in p or "beforeTurnId" in p:
            key = p.get("lastTurnId", p.get("beforeTurnId"))
            indices = [i for i, item in enumerate(saved[thread]["items"]) if item.get("turnId", "t") == key]
            end = max(indices) + 1 if "lastTurnId" in p else min(indices)
            saved[thread]["items"] = saved[thread]["items"][:end]
        if p.get("attachToSource"):
            # The native server carries the parent context without displaying
            # those messages again in the attached thread's items list.
            saved[thread]["inherited"] = saved[thread]["items"]
            saved[thread]["items"] = []
        emit(id=msg["id"], result=opened(saved[thread]))
    elif method == "thread/name/set":
        saved[thread]["name"] = p["name"]
        emit(id=msg["id"], result={})
    elif method == "thread/turns/list":
        emit(id=msg["id"], result={"data": [dict(id="t1", status="completed",
                                                   items=saved[thread]["items"][:2])]})
    elif method == "thread/compact/start":
        emit(id=msg["id"], result={})
        event("turn/started", turn={"id": str(turn)})
        event("thread/compacted", turnId=str(turn))
        done("completed")
    elif method == "turn/steer":
        assert p["expectedTurnId"] == str(turn)
        emit(id=msg["id"], result={"turnId": str(turn)})
        answer("Steered: " + p["input"][0]["text"])
    elif method == "review/start":
        emit(id=msg["id"], result={"turn": {"id": str(turn)}, "reviewThreadId": thread})
        event("item/completed", turnId=str(turn),
              item=dict(id="rev", type="exitedReviewMode", review="Check units."))
        answer("Check units.")
    elif method == "skills/list":
        emit(id=msg["id"], result={"data": [{"cwd": os.getcwd(), "skills": [
            dict(name="paper", description="Paper notes", path="/fixture/SKILL.md", enabled=True)]}]})
    elif method == "mcpServerStatus/list":
        emit(id=msg["id"], result={"data": [dict(name="catalog", authStatus="notLoggedIn",
                                                 tools={"lookup": {"description": "Look up a DOI"}})]})
    elif method == "account/rateLimits/read":
        emit(id=msg["id"], result=dict(rateLimits={"primary": {"usedPercent": 25}}))
    elif method == "model/list":
        if p.get("cursor") == "more":
            emit(id=msg["id"], result={"data": [model("demo-beta", ["low", "medium"])]})
        else:
            emit(id=msg["id"], result={"data": [model("demo-alpha", ["low", "high"])],
                                        "nextCursor": "more"})
    elif method == "thread/list":
        assert p["cwd"] == os.getcwd() or os.getenv("HARNEOV_TEST_WORKSPACE")
        assert p.get("attachedToThreadId") or "cli" in p["sourceKinds"]
        assert p["currentAccountOnly"]
        entries = [metadata(r) for r in saved.values()
                   if r.get("attachedToThreadId") == p.get("attachedToThreadId")]
        if os.getenv("HARNEOV_TEST_WORKSPACE"):
            assert p["sortKey"] == "updated_at"
            if os.path.basename(p["cwd"]) == "Empty":
                emit(id=msg["id"], result={"data": []})
                continue
            if os.path.basename(p["cwd"]) == "Unavailable":
                emit(id=msg["id"], error={"code": -1, "message": "Test list failure"})
                continue
            for entry in entries:
                entry.update(cwd=p["cwd"], preview="First prompt", updatedAt=1735689600)
            entries.append(dict(id="outside", name="Unrelated", cwd="/elsewhere"))
        if p.get("cursor") == "older":
            emit(id=msg["id"], result={"data": entries[1:]})
        else:
            emit(id=msg["id"], result={"data": entries[:1], "nextCursor": "older"})
    elif method == "thread/read":
        if thread in saved:
            emit(id=msg["id"], result={"thread": metadata(saved[thread])})
            continue
        assert p["threadId"] == "child"
        emit(id=msg["id"], result={"thread":{"id":"child","historyMode":"legacy",
            "turns":[{"items":[{"type":"agentMessage","text":"Child verified units."}]}]}})
    elif method == "thread/resume":
        key = p["threadId"]
        if key == "session-04499e" and locked:
            locked = False
            saved[key]["status"] = {"type": "active"}  # stale picker status after release
            emit(id=msg["id"], error={"code": -32600,
                                      "message": "thread session-04499e already has an active writer"})
            continue
        assert p["excludeTurns"] == (saved[key]["historyMode"] == "paginated")
        passage_policy.discard(key)
        emit(id=msg["id"], result=opened(saved[key]))
    elif method == "thread/items/list":
        key = p["threadId"]
        assert p["sortDirection"] == "asc"
        if key == "broken":
            emit(id=msg["id"], error={"code": -1, "message": "History unavailable"})
            continue
        rows = [{"item": i, "turnId": i.get("turnId", "t")} for i in saved[key]["items"]]
        if len(rows) <= 1 or p.get("cursor"):
            emit(id=msg["id"], result={"data": rows[1:] if p.get("cursor") else rows})
        else:
            emit(id=msg["id"], result={"data": rows[:1], "nextCursor": "page2"})
    elif method == "thread/unsubscribe":
        assert thread in saved
        assert thread not in active, "Closed chat left a turn running"
        emit(id=msg["id"], result={"status": "unsubscribed"})
    elif method == "turn/start":
        assert p["threadId"] == thread
        prompt = p["input"][0]["text"]
        info = saved[thread]
        if prompt == "side question":
            replies = [item["text"] for item in info["inherited"] if item["type"] == "agentMessage"]
            assert replies == ["π final 1 early answer"]
            assert json.loads(p["input"][1]["text"].split("[Neovim context] ")[1])["text"] == "early"
        info["items"].append(dict(type="userMessage", content=p["input"], turnId=str(turn)))
        if info["name"] == "New conversation":
            info["name"] = prompt[:64]
        info["model"] = p.get("model", info["model"])
        info["reasoningEffort"] = p.get("effort", info["reasoningEffort"])
        if prompt.startswith("verify attachments"):
            texts=[part["text"] for part in p["input"] if part["type"]=="text"]
            assert any("unsaved fixture" in t for t in texts)
            assert any("selected words" in t for t in texts)
            assert any("compiler warning" in t for t in texts)
            assert any("qf message" in t for t in texts)
            assert any("paper contents" in t for t in texts)
            assert not any("must stay local" in t for t in texts)
            assert any(part["type"]=="localImage" and part["path"].endswith("plot.png") for part in p["input"])
            assert any(part["type"]=="skill" and part["name"]=="paper" for part in p["input"])
        if prompt in ("plan request","execute"):
            assert p["collaborationMode"]["mode"] == ("plan" if prompt=="plan request" else "default")
            if prompt=="plan request":
                assert p["sandboxPolicy"]["type"] == "readOnly"
            else:
                assert p["sandboxPolicy"]["type"] == "workspaceWrite"
        if prompt == "show tools":
            emit(id=msg["id"], result={"turn": {"id": str(turn)}})
            event("turn/plan/updated",turnId=str(turn),plan=[{"step":"Derive", "status":"completed"}])
            diff="--- a/main.jl\n+++ b/main.jl\n@@ -1 +1 @@\n-x=1\n+x=2"
            event("turn/diff/updated",turnId=str(turn),diff=diff)
            items = [
                dict(id="cmd",type="commandExecution",command="julia test.jl",aggregatedOutput="all passed",exitCode=0),
                dict(id="file",type="fileChange",changes=[dict(path="main.jl",kind={"type":"update"},diff=diff)]),
                dict(id="mcp",type="mcpToolCall",server="catalog",tool="lookup",result={"title":"A"}),
                dict(id="summary",type="reasoning",summary=["Checking units"],content=["internal fixture"]),
                dict(id="agents",type="collabAgentToolCall",tool="spawnAgent",receiverThreadIds=["child"],
                     agentsStates={"child":dict(status="completed",message="Checked units")}),
            ]
            for item in items:
                event("item/started",turnId=str(turn),item=dict(item,status="inProgress"))
                if item["id"]=="cmd":
                    event("item/commandExecution/outputDelta",turnId=str(turn),itemId="cmd",delta="running")
                item["status"]="completed"
                event("item/completed",turnId=str(turn),item=item)
                info["items"].append(item)
            answer("Finished tools.")
            continue
        if prompt == "settings":
            emit(id=msg["id"], result={"turn": {"id": str(turn)}})
            answer(p["model"] + " / " + p["effort"])
            continue
        if prompt == "error":
            active.pop(thread)
            emit(id=msg["id"], error={"code": -32602, "message": "Test rejection"})
            continue
        emit(id=msg["id"], result={"turn": {"id": str(turn), "status": "inProgress"}})
        if prompt.startswith("Act as a scientific manuscript editor."):
            assert p["sandboxPolicy"] == {"type": "readOnly", "networkAccess": False}
            assert p["approvalPolicy"] == "never"
            passage_policy.add(thread)
            quote = json.loads(prompt.split("Selected manuscript (JSON): ")[1].split("\n")[0])
            instruction = prompt.split("Author's request:\n")[1]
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
        if thread in passage_policy:
            assert p["sandboxPolicy"]["type"] == "workspaceWrite"
            assert p["approvalPolicy"] == "on-request" and "outputSchema" not in p
            passage_policy.discard(thread)
        if prompt == "wait":
            continue
        if prompt in ("ask color", "ask several", "ask then finish"):
            questions = [dict(title="Which color?", options=["Red", "Blue"])]
            if prompt == "ask several":
                questions.append(dict(title="Why?", options=None))
            item = dict(type="agentMessage", id="q"+str(turn), delivery="async",
                        text="Which color?\n- Red\n- Blue", questions=questions)
            event("item/started", turnId=str(turn), item=item)
            event("item/completed", turnId=str(turn), item=item)
            event("turn/plan/updated", turnId=str(turn),
                  plan=[dict(step="Continued while pending", status="completed")])
            if prompt == "ask then finish":
                answer("Done before reply.")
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
