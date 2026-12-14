#!/usr/bin/env bash
# Testa o servidor MCP (devnotes-mcp) do Flatpak instalado, sem tocar nas suas
# notas: cria notas de exemplo numa pasta temporária, conversa com o servidor
# por JSON-RPC (stdio) e confere as respostas. Também roda as provas da fase 0
# (draw.io fora da tela e diálogo de permissão).
# Uso: tools/mcp-test.sh [pasta-de-saída]
set -euo pipefail
APP_ID=io.github.ronaldomafra.DevNotes
OUT="${1:-$(mktemp -d "${TMPDIR:-/tmp}/devnotes-mcp.XXXXXX")}"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
NOTES="$OUT/notes"
rm -rf "$NOTES" "$OUT/config"
mkdir -p "$NOTES/My Project/Backend/assets" "$OUT/config"
cat > "$NOTES/My Project/Backend/Auth flow.md" <<'MD'
# Auth flow

Tokens are short-lived *JWTs*.

![Diagrama](assets/auth-flow-diagrama-1.drawio.svg)

```mermaid
flowchart LR
  A --> B
```
MD
printf '# Ideas\n\nKeyboard-first navigation.\n' > "$NOTES/My Project/Ideas.md"
printf 'plain text note\n' > "$NOTES/My Project/Backend/todo.txt"

run() {
	flatpak run --command=devnotes-mcp \
		--filesystem="$OUT" \
		--env=GSETTINGS_BACKEND=memory \
		--env=DEVNOTES_NOTES_DIR="$NOTES" \
		--env=DEVNOTES_CONFIG_HOME="$OUT/config" \
		--env=DEVNOTES_CACHE_HOME="$OUT/cache" \
		"$APP_ID" "$@"
}

python3 - "$OUT" <<'PY'
import json, subprocess, sys, os, hashlib
out = sys.argv[1]
notes = os.path.join(out, "notes")
fails = 0
def check(name, cond, detail=""):
    global fails
    print(("PASS " if cond else "FAIL ") + name + ("" if cond else f"  {str(detail)[:300]}"))
    if not cond: fails += 1

# An external notebook: a "project" folder of the user, registered like the app does.
project = os.path.join(out, "project")
os.makedirs(project, exist_ok=True)
with open(os.path.join(project, "README.md"), "w") as f: f.write("# Project X\n")
os.makedirs(os.path.join(out, "config", "dev-notes"), exist_ok=True)
with open(os.path.join(out, "config", "dev-notes", "external-notebooks.ini"), "w") as f:
    f.write(f"[notebook-0]\nname=Project X\npath={project}\ncolor=rgb(53,132,228)\n")

cmd = ["flatpak", "run", "--command=devnotes-mcp", f"--filesystem={out}",
       "--env=GSETTINGS_BACKEND=memory", f"--env=DEVNOTES_NOTES_DIR={notes}",
       f"--env=DEVNOTES_CONFIG_HOME={out}/config", f"--env=DEVNOTES_CACHE_HOME={out}/cache",
       "io.github.ronaldomafra.DevNotes"]
p = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                     stderr=open(os.path.join(out, "server.log"), "w"), text=True, bufsize=1)
next_id = 0
elicitations = []          # questions the server asked
answer = "deny"            # what the "user" answers: once | session | deny | decline

def send(msg):
    p.stdin.write(json.dumps(msg) + "\n"); p.stdin.flush()

def rpc(method, params=None, notify=False):
    global next_id
    msg = {"jsonrpc": "2.0", "method": method}
    if params is not None: msg["params"] = params
    if notify:
        send(msg); return None
    next_id += 1
    msg["id"] = next_id
    send(msg)
    while True:
        m = json.loads(p.stdout.readline())
        if "method" in m and "id" in m:         # the server asks something
            if m["method"] == "elicitation/create":
                elicitations.append(m["params"])
                if answer == "decline":
                    send({"jsonrpc": "2.0", "id": m["id"], "result": {"action": "decline"}})
                else:
                    send({"jsonrpc": "2.0", "id": m["id"], "result": {"action": "accept", "content": {"decision": answer}}})
            else:
                send({"jsonrpc": "2.0", "id": m["id"], "error": {"code": -32601, "message": "no"}})
            continue
        if m.get("id") == next_id:
            return m

def call(_tool, **args):
    r = rpc("tools/call", {"name": _tool, "arguments": args})
    return r.get("result", r)

def sc(r): return r.get("structuredContent", {})
def err(r): return r.get("isError") is True
def read(path):
    with open(path) as f: return f.read()
def sha(text): return hashlib.sha256(text.encode()).hexdigest()

r = rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {"elicitation": {}},
                       "clientInfo": {"name": "mcp-test", "version": "1"}})
check("initialize", r.get("result", {}).get("serverInfo", {}).get("name") == "dev-notes", r)
check("protocol version echoed", r["result"].get("protocolVersion") == "2025-06-18", r)
rpc("notifications/initialized", notify=True)
check("ping", rpc("ping").get("result") == {})

READ_TOOLS = ("list_notebooks", "read_note", "list_notes", "search_notes", "scan_folder", "read_file", "read_diagram")
tools = rpc("tools/list")["result"]["tools"]
names = {t["name"] for t in tools}
expected = {"list_notebooks", "read_note", "list_notes", "search_notes", "create_notebook", "create_folder",
            "create_note", "update_note", "add_mermaid", "delete_note",
            "scan_folder", "read_file", "link_folder", "unlink_folder", "rename_linked_folder",
            "create_diagram", "convert_mermaid_block", "read_diagram", "update_diagram"}
check("tools/list", expected <= names, names)
check("tools have input schema", all(t["inputSchema"]["type"] == "object" for t in tools))
check("read-only hints", all(t["annotations"]["readOnlyHint"] == (t["name"] in READ_TOOLS) for t in tools))

# --- reading
r = call("list_notebooks")
nbs = sc(r)["notebooks"]
nb = next((n for n in nbs if n["name"] == "My Project"), None)
check("list_notebooks finds My Project", nb is not None, nbs)
check("list_notebooks counts notes", nb and nb["notes"] == 3, nb)
check("list_notebooks lists folders", nb and "Backend" in nb["folders"], nb)
ext = next((n for n in nbs if n["name"] == "Project X"), None)
check("external notebook is listed read-only", ext and ext["kind"] == "external" and ext["writable"] is False, ext)
check("text content mirrors structured", json.loads(r["content"][0]["text"]) == r["structuredContent"])

r = call("read_note", notebook="My Project", path="Backend/Auth flow.md")
check("read_note content", sc(r).get("content", "").startswith("# Auth flow"), r)
check("read_note drawings", sc(r).get("drawings") == ["assets/auth-flow-diagrama-1.drawio.svg"], sc(r).get("drawings"))
check("read_note mermaid count", sc(r).get("mermaid_blocks") == 1)
check("read_note revision", sc(r).get("revision") == sha(read(f"{notes}/My Project/Backend/Auth flow.md")))
check("read_note without extension", sc(call("read_note", notebook="My Project", path="Backend/Auth flow")).get("path") == "Backend/Auth flow.md")
check("read_note .txt", sc(call("read_note", notebook="My Project", path="Backend/todo.txt")).get("content") == "plain text note\n")
check("path escaping the notebook is refused", err(call("read_note", notebook="My Project", path="../../etc/passwd")))
check("absolute path is refused", err(call("read_note", notebook="My Project", path="/etc/passwd")))
r = call("read_note", notebook="Nope", path="x")
check("unknown notebook is a tool error", err(r) and "My Project" in r["content"][0]["text"], r)

r = sc(call("list_notes", notebook="My Project"))
check("list_notes whole notebook", sorted(n["path"] for n in r["notes"]) == ["Backend/Auth flow.md", "Backend/todo.txt", "Ideas.md"], r)
r = sc(call("list_notes", notebook="My Project", folder="Backend", recursive=False))
check("list_notes one folder", sorted(n["path"] for n in r["notes"]) == ["Backend/Auth flow.md", "Backend/todo.txt"], r)
r = sc(call("list_notes", notebook="My Project", recursive=False))
check("list_notes root only", [n["path"] for n in r["notes"]] == ["Ideas.md"] and r["folders"] == ["Backend"], r)
check("list_notes unknown folder", err(call("list_notes", notebook="My Project", folder="Nope")))

r = sc(call("search_notes", query="jwts"))
check("search_notes by text", [x["path"] for x in r["results"]] == ["Backend/Auth flow.md"] and "JWTs" in r["results"][0]["snippet"], r)
r = sc(call("search_notes", query="ideas", notebook="My Project"))
check("search_notes by name", [x["path"] for x in r["results"]] == ["Ideas.md"], r)

# --- writing in Dev Notes' own storage (no questions asked)
n0 = len(elicitations)
r = call("create_notebook", name="MCP Test", color="#e01b24")
check("create_notebook", not err(r) and os.path.isdir(f"{notes}/MCP Test"), r)
check("create_notebook twice fails", err(call("create_notebook", name="MCP Test")))
check("create_notebook bad name", err(call("create_notebook", name="../x")))
r = call("create_folder", notebook="MCP Test", path="Docs/API")
check("create_folder nested", not err(r) and os.path.isdir(f"{notes}/MCP Test/Docs/API"), r)
r = call("create_note", notebook="MCP Test", path="Docs/API/Login", content="# Login\n\n## Flow\n\nSteps.\n\n## Errors\n\nNone.\n")
check("create_note adds .md", not err(r) and sc(r)["path"] == "Docs/API/Login.md" and read(f"{notes}/MCP Test/Docs/API/Login.md").startswith("# Login"), r)
check("create_note does not overwrite", err(call("create_note", notebook="MCP Test", path="Docs/API/Login.md", content="x")))
r = call("create_note", notebook="MCP Test", path="New/Deep/note.txt", content="t")
check("create_note creates folders, keeps .txt", not err(r) and read(f"{notes}/MCP Test/New/Deep/note.txt") == "t", r)
rev = sc(call("read_note", notebook="MCP Test", path="Docs/API/Login.md"))["revision"]
r = call("update_note", notebook="MCP Test", path="Docs/API/Login.md", content="Appended.", mode="append", revision=rev)
check("update_note append", not err(r) and read(f"{notes}/MCP Test/Docs/API/Login.md").endswith("None.\n\nAppended.\n"), r)
check("update_note stale revision refused", err(call("update_note", notebook="MCP Test", path="Docs/API/Login.md", content="x", revision=rev)))
r = call("add_mermaid", notebook="MCP Test", path="Docs/API/Login.md", code="flowchart LR\n  A --> B", after_heading="Flow")
text = read(f"{notes}/MCP Test/Docs/API/Login.md")
check("add_mermaid after heading", not err(r) and text.index("```mermaid") > text.index("## Flow") and text.index("```mermaid") < text.index("## Errors"), text)
check("add_mermaid unknown heading", err(call("add_mermaid", notebook="MCP Test", path="Docs/API/Login.md", code="graph TD\n A", after_heading="Nope")))
r = call("update_note", notebook="MCP Test", path="Docs/API/Login.md", content="# Replaced\n")
check("update_note replace", not err(r) and read(f"{notes}/MCP Test/Docs/API/Login.md") == "# Replaced\n", r)
r = call("delete_note", notebook="MCP Test", path="New/Deep/note.txt")
check("delete_note goes to the app trash", not err(r) and not os.path.exists(f"{notes}/MCP Test/New/Deep/note.txt")
      and os.path.exists(f"{notes}/.trash/MCP Test/New/Deep/note.txt"), r)
check("own notebooks never ask", len(elicitations) == n0, elicitations[n0:])

# --- external notebook: every change asks the user
readme = f"{project}/README.md"
answer = "deny"
r = call("update_note", notebook="Project X", path="README.md", content="hacked\n")
check("external: denied change refused", err(r) and read(readme) == "# Project X\n", r)
check("external: the user was asked", len(elicitations) == n0 + 1 and "Project X" in elicitations[-1]["message"], elicitations[-1:])
answer = "decline"
check("external: declined = denied", err(call("create_note", notebook="Project X", path="new.md", content="x")) and not os.path.exists(f"{project}/new.md"))
answer = "once"
r = call("update_note", notebook="Project X", path="README.md", content="Added by the agent.", mode="append")
check("external: allowed once", not err(r) and read(readme).endswith("Added by the agent.\n"), r)
n1 = len(elicitations)
answer = "deny"
check("external: 'once' asks again next time", err(call("create_note", notebook="Project X", path="a.md", content="a")) and len(elicitations) == n1 + 1)
answer = "session"
r = call("create_note", notebook="Project X", path="b.md", content="b")
n2 = len(elicitations)
r2 = call("create_note", notebook="Project X", path="c.md", content="c")
check("external: allowed for the session", not err(r) and not err(r2) and os.path.exists(f"{project}/c.md") and len(elicitations) == n2, (r, r2))

# --- linked folders: a project's docs inside a notebook, without copying
src = os.path.join(out, "app-src")
for d in ("docs/api", "node_modules/pkg", ".git", "src"):
    os.makedirs(os.path.join(src, d), exist_ok=True)
files = {"README.md": "# App\n", "notes.txt": "plain\n", "docs/api/login.md": "# Login\n\nOriginal.\n",
         "src/main.c": "int main(){}\n", "node_modules/pkg/readme.md": "# pkg\n", ".git/HEAD": "ref\n"}
for rel, text in files.items():
    with open(os.path.join(src, rel), "w") as f: f.write(text)
def snapshot(root):
    snap = {}
    for d, _, fs in os.walk(root):
        for n in fs:
            path = os.path.join(d, n)
            snap[os.path.relpath(path, root)] = read(path)
    return snap
before = snapshot(src)

r = sc(call("scan_folder", path=src))
check("scan_folder: .md/.txt only, skips node_modules and hidden",
      sorted(f["path"] for f in r.get("files", [])) == ["README.md", "docs/api/login.md", "notes.txt"], r)
check("scan_folder: per-folder counts", {f["path"]: f["files"] for f in r.get("folders", [])} == {"docs": 1, "docs/api": 1}, r)
r = sc(call("scan_folder", path=src, extensions=["c"]))
check("scan_folder: custom extensions", [f["path"] for f in r.get("files", [])] == ["src/main.c"], r)
check("scan_folder: not a folder", err(call("scan_folder", path=os.path.join(src, "README.md"))))
check("scan_folder: relative path refused", err(call("scan_folder", path="app-src")))
r = sc(call("read_file", path=os.path.join(src, "docs/api/login.md")))
check("read_file", r.get("content") == "# Login\n\nOriginal.\n", r)

n0 = len(elicitations)
r = sc(call("link_folder", notebook="Imported", source=src))
check("link_folder creates the notebook and links", r.get("notebook_created") is True and r.get("folder") == "app-src" and r.get("notes") == 3, r)
check("link_folder asks nothing and copies nothing", len(elicitations) == n0 and not os.path.exists(f"{notes}/Imported/app-src"))
check("link_folder twice is refused", err(call("link_folder", notebook="Imported", source=src)))
r = sc(call("link_folder", notebook="Project X", source=src, name="Linked docs"))
check("link_folder into an external notebook (nothing written there)", r.get("folder") == "Linked docs" and r.get("notes") == 3
      and not os.path.exists(f"{project}/Linked docs"), r)
r = sc(call("list_notes", notebook="Project X"))
check("external notebook lists the linked notes", "Linked docs/docs/api/login.md" in [n["path"] for n in r.get("notes", [])], r)
check("unlink from the external notebook", sc(call("unlink_folder", notebook="Project X", folder="Linked docs")).get("unlinked") is True)
nb = next((n for n in sc(call("list_notebooks"))["notebooks"] if n["name"] == "Imported"), {})
check("list_notebooks shows the linked folder",
      [l["folder"] for l in nb.get("linked_folders", [])] == ["app-src"] and nb["linked_folders"][0]["writable"] is False, nb)
r = sc(call("list_notes", notebook="Imported"))
check("list_notes marks linked notes", all(n.get("linked_folder") == "app-src" for n in r["notes"]) and len(r["notes"]) == 3, r)
r = sc(call("read_note", notebook="Imported", path="app-src/docs/api/login.md"))
check("read_note in a linked folder", r.get("content", "").startswith("# Login"), r)
r = sc(call("search_notes", query="Original"))
check("search finds linked notes", any(x["path"] == "app-src/docs/api/login.md" for x in r.get("results", [])), r)

answer = "deny"
n0 = len(elicitations)
r = call("update_note", notebook="Imported", path="app-src/docs/api/login.md", content="changed\n")
check("linked: change asks the user", err(r) and len(elicitations) == n0 + 1 and "linked folder" in elicitations[-1]["message"], elicitations[-1:])
check("linked: denied changes leave the folder untouched", snapshot(src) == before)
check("linked: create note asks too", err(call("create_note", notebook="Imported", path="app-src/new.md", content="x")) and len(elicitations) == n0 + 2)
check("linked: create folder asks too", err(call("create_folder", notebook="Imported", path="app-src/docs/more")) and len(elicitations) == n0 + 3)
check("linked: delete asks too", err(call("delete_note", notebook="Imported", path="app-src/notes.txt")) and len(elicitations) == n0 + 4)
check("linked: nothing changed after 4 denials", snapshot(src) == before)
check("notebook root of Imported stays free", not err(call("create_note", notebook="Imported", path="Summary.md", content="# Summary\n")) and len(elicitations) == n0 + 4)

answer = "once"
r = call("update_note", notebook="Imported", path="app-src/docs/api/login.md", content="Added by the agent.", mode="append")
check("linked: allowed change edits the file in place", not err(r) and read(f"{src}/docs/api/login.md").endswith("Added by the agent.\n"), r)
r = call("create_note", notebook="Imported", path="app-src/docs/new.md", content="# New\n")
check("linked: allowed new note lands in the source folder", not err(r) and os.path.exists(f"{src}/docs/new.md"), r)

r = sc(call("rename_linked_folder", notebook="Imported", folder="app-src", new_name="App docs"))
check("rename_linked_folder (nickname)", r.get("folder") == "App docs" and os.path.isdir(src) and snapshot(src) != {}, r)
paths = [n["path"] for n in sc(call("list_notes", notebook="Imported"))["notes"]]
check("notes follow the new name", "App docs/docs/api/login.md" in paths and not any(p.startswith("app-src/") for p in paths), paths)
check("rename to a taken name refused", err(call("rename_linked_folder", notebook="Imported", folder="App docs", new_name="Summary.md"))
      or err(call("rename_linked_folder", notebook="Imported", folder="App docs", new_name="a/b")))
call("rename_linked_folder", notebook="Imported", folder="App docs", new_name="app-src")

r = sc(call("unlink_folder", notebook="Imported", folder="app-src"))
check("unlink_folder", r.get("unlinked") is True, r)
check("unlink keeps the files", os.path.exists(f"{src}/README.md") and os.path.exists(f"{src}/docs/new.md"))
check("unlinked folder is gone from the notebook",
      not any(n["path"].startswith("app-src/") for n in sc(call("list_notes", notebook="Imported"))["notes"]))
check("unlink of a non-link is refused", err(call("unlink_folder", notebook="Imported", folder="app-src")))

# --- draw.io diagrams (rendered off screen, same files as the app)
import re, time
nbdir = f"{notes}/MCP Test"
call("create_note", notebook="MCP Test", path="Arch.md", content="# Arch\n\n## Overview\n\nText.\n\n## End\n")
t0 = time.time()
r = call("create_diagram", notebook="MCP Test", path="Arch.md", after_heading="Overview",
         mermaid="flowchart LR\n  App[Mobile app] -->|HTTPS| Api[REST API]\n  Api --> Db[(Postgres)]")
text = read(f"{nbdir}/Arch.md")
svgfile = f"{nbdir}/assets/arch-diagrama-1.drawio.svg"
check("create_diagram from Mermaid", not err(r) and sc(r).get("diagram") == "assets/arch-diagrama-1.drawio.svg" and os.path.exists(svgfile), r)
print(f"INFO create_diagram took {time.time() - t0:.1f}s")
check("create_diagram: image under the heading, Mermaid kept",
      text.index("![Diagrama](assets/arch-diagrama-1.drawio.svg)") > text.index("## Overview")
      and text.index("```mermaid-original drawio=assets/arch-diagrama-1.drawio.svg") < text.index("## End"), text)
svg = read(svgfile) if os.path.exists(svgfile) else ""
check("create_diagram: SVG has the uncompressed model", "<svg" in svg and "&lt;mxGraphModel" in svg and "Mobile app" in svg, svg[:200])
# Two arrows: each is a line and an arrowhead in the drawing (before the fix
# for the off-screen zoom, arrows with bends came out empty).
body = svg[svg.find(">", svg.find("<svg")) + 1:]
check("create_diagram: arrows are drawn", body.count("<path") >= 4, body.count("<path"))
check("create_diagram: shapes reported", {"Mobile app", "REST API", "Postgres"} <= set(sc(r).get("shapes", [])), sc(r).get("shapes"))
check("read_note lists the drawing", "assets/arch-diagrama-1.drawio.svg" in sc(call("read_note", notebook="MCP Test", path="Arch.md"))["drawings"])

r = sc(call("read_diagram", notebook="MCP Test", path="Arch.md"))
d = (r.get("diagrams") or [{}])[0]
check("read_diagram: xml, labels and Mermaid source",
      "<mxGraphModel" in d.get("drawio_xml", "") and "HTTPS" in d.get("arrows", []) and "Api --> Db" in d.get("mermaid_original", ""), d)

xml = d.get("drawio_xml", "").replace("Postgres", "SQLite")
r = call("update_diagram", notebook="MCP Test", path="Arch.md", diagram="assets/arch-diagrama-1.drawio.svg", drawio_xml=xml, revision=d.get("revision"))
check("update_diagram with edited XML", not err(r) and "SQLite" in sc(r).get("shapes", []) and "SQLite" in read(svgfile), r)
check("update_diagram stale revision refused", err(call("update_diagram", notebook="MCP Test", path="Arch.md",
      diagram="assets/arch-diagrama-1.drawio.svg", drawio_xml=xml, revision=d.get("revision"))))
r = call("update_diagram", notebook="MCP Test", path="Arch.md", diagram="assets/arch-diagrama-1.drawio.svg",
         mermaid="flowchart TD\n  A[Web] --> B[Gateway]")
text = read(f"{nbdir}/Arch.md")
check("update_diagram with Mermaid updates the kept code", not err(r) and sc(r).get("note_changed") is True
      and "A[Web] --> B[Gateway]" in text and "Api --> Db" not in text and "Gateway" in read(svgfile), r)
check("create_diagram needs mermaid or drawio_xml", err(call("create_diagram", notebook="MCP Test", path="Arch.md")))
check("create_diagram rejects non draw.io XML", err(call("create_diagram", notebook="MCP Test", path="Arch.md", drawio_xml="<svg/>")))
check("read_diagram outside the notebook refused", err(call("read_diagram", notebook="MCP Test", path="Arch.md", diagram="../../../x.drawio.svg")))

call("create_note", notebook="MCP Test", path="Docs/Seq.md", content="# Seq\n\n```mermaid\nsequenceDiagram\n  Alice->>Bob: Hi\n```\n\nAfter.\n")
r = call("convert_mermaid_block", notebook="MCP Test", path="Docs/Seq.md")
text = read(f"{nbdir}/Docs/Seq.md")
check("convert_mermaid_block like the app's Edit", not err(r)
      and text.startswith("# Seq\n\n![Diagrama](assets/seq-diagrama-1.drawio.svg)\n\n```mermaid-original drawio=assets/seq-diagrama-1.drawio.svg\nsequenceDiagram")
      and text.endswith("After.\n") and os.path.exists(f"{nbdir}/Docs/assets/seq-diagrama-1.drawio.svg"), text)
check("convert_mermaid_block: no block left", err(call("convert_mermaid_block", notebook="MCP Test", path="Docs/Seq.md")))

# (the external notebook was allowed for the session above)
n0 = len(elicitations)
r = call("create_diagram", notebook="Project X", path="README.md", mermaid="flowchart LR\n A --> B")
check("external: the session grant covers diagrams", not err(r) and len(elicitations) == n0
      and os.path.exists(f"{project}/assets/readme-diagrama-1.drawio.svg"), r)

r = rpc("tools/call", {"name": "nope", "arguments": {}})
check("unknown tool is a protocol error", "error" in r, r)
r = rpc("does/not/exist")
check("unknown method", r.get("error", {}).get("code") == -32601, r)

p.stdin.close()
p.wait(timeout=20)
check("server exits when stdin closes", p.returncode == 0, p.returncode)

# --read-only
p2 = subprocess.run(cmd + ["--read-only"], input=json.dumps({"jsonrpc": "2.0", "id": 1, "method": "tools/list"}) + "\n",
                    capture_output=True, text=True, timeout=30)
ro = sorted(t["name"] for t in json.loads(p2.stdout.splitlines()[0])["result"]["tools"])
check("--read-only lists only read tools", ro == sorted(READ_TOOLS), ro)
check("stdout has only protocol messages", all(l.startswith("{") for l in p2.stdout.splitlines()), p2.stdout[:200])

sys.exit(1 if fails else 0)
PY
status=$?

echo "--- probes"
run --probe-drawio="$OUT/probe.drawio.svg" 2>&1 | grep PROBE || true
if grep -q '<svg' "$OUT/probe.drawio.svg" 2>/dev/null && grep -q 'content=' "$OUT/probe.drawio.svg"; then
	echo "PASS draw.io SVG has the editable diagram"
else
	echo "FAIL draw.io SVG"; status=1
fi
run --probe-dialog="$OUT/probe-dialog.png" 2>&1 | grep PROBE || true
[ -s "$OUT/probe-dialog.png" ] && echo "PASS permission dialog screenshot" || { echo "FAIL permission dialog"; status=1; }

echo "Output in $OUT (server log: $OUT/server.log)"
exit $status
