## Edit mode of the dashboard, compiled to JavaScript and embedded by `site.nim`, which
## writes the markup used here. It writes nothing but the browser's own storage.

import std/[dom, strutils, sugar]
import yammy
import domain, config, patch

proc field(json, name: cstring): cstring {.importjs: "JSON.parse(#)[#]".}
proc wellFormed(s: cstring): cstring {.importjs: "new TextDecoder().decode(new TextEncoder().encode(#))".}
proc saveAs(name, text: cstring) {.importjs: """((name, text) => {
  const a = document.createElement('a');
  a.href = URL.createObjectURL(new Blob([text])); a.download = name; a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 1e4) })(#, #)""".}
proc pathname(a: Element): cstring {.importjs: "#.pathname".}

func id(name: cstring): Element = {.cast(noSideEffect).}: document.getElementById(name)

let
  path = $id("config").textContent.field("path")
  yaml = $id("config").textContent.field("yaml")
  current = parseConfig(yaml)
  watch = $id("config").getAttribute("data-watch")
  # other sites can share the origin: the home page tells them apart
  key = cstring("forcella:pending:" & $document.querySelector(".brand").pathname)
  rows = document.querySelectorAll("tr[data-sha]")
  toggles = document.querySelectorAll("button[data-edit]")

var
  pending: seq[Choice]
  editing, saved = false

# ------------------------------------------------------------------ state ---

proc applied(c: Choice): bool =
  ## Already in the configuration: the patch did its job.
  for w in current.watches:
    if w.id == c.watch and c.override.commit in w: return true

proc load() =
  ## Other pages and tabs change the same choices.
  var text: cstring
  try: text = window.localStorage.getItem(key)
  except: return # no storage: the choices live as long as the page
  pending = @[]
  if text.isNil: return
  var issue = ""
  for c in ($text).fromYaml(seq[Choice], issue):
    if not c.applied: pending.add c

proc store() =
  try: window.localStorage.setItem(key, pending.toYaml.cstring)
  except: discard

proc remove(watch, sha: string) =
  load()
  for i in countdown(pending.high, 0):
    if pending[i].watch == watch and pending[i].override.commit == sha: pending.delete(i)
  store()

proc choose(c: Choice) =
  remove(c.watch, c.override.commit)
  pending.add c
  store()

# --------------------------------------------------------------- elements ---

proc element(tag, class: cstring, text = ""): Element =
  result = document.createElement(tag)
  if class.len > 0: result.className = class
  result.textContent = text.cstring

proc button(text, about: string, action: proc ()): Element =
  result = element("button", "quiet", text)
  result.setAttribute("type", "button")
  result.setAttribute("aria-label", cstring(text & " " & about))
  result.addEventListener("click", proc (e: Event) = action())

proc show(e: Element, visible: bool) =
  if visible: e.removeAttribute("hidden") else: e.setAttribute("hidden", "")

proc pendingFor(row: Element): int =
  for i, c in pending:
    if c.watch == watch and c.override.commit == $row.getAttribute("data-sha"): return i
  -1

proc describe(o: Override): string = $o.action & ": " & o.reason

proc refresh()

# ------------------------------------------------------------------- rows ---

proc drawRow(row: Element, asking = noAction) =
  ## Under the subject: the pending choice, or the actions, or the form asking for a reason.
  let sha = $row.getAttribute("data-sha")
  let box = row.querySelector(".choice")
  box.textContent = ""
  let chosen = row.pendingFor
  if chosen >= 0:
    box.appendChild element("span", "chip", "pending")
    box.appendChild element("span", "", pending[chosen].override.describe)
    box.appendChild button("Undo", sha.short, proc () =
      remove(watch, sha)
      refresh()
      if editing: box.querySelector("button").focus())
    return
  if not editing: return
  if asking == noAction:
    for (action, text) in {ignore: "Ignore", ported: "Ported"}:
      capture action, text:
        box.appendChild button(text, sha.short, proc () = drawRow(row, action))
    return
  let form = element("form", "")
  let label = element("label", "", if asking == ignore: "Why ignore it?" else: "Where was it ported?")
  let input = element("input", "")
  for (name, value) in {"required": "", "pattern": ".*\\S.*", "title": "A reason is required", "autocomplete": "off"}:
    input.setAttribute(name.cstring, value.cstring)
  label.appendChild input
  let add = element("button", "quiet", "Add")
  form.appendChild label
  form.appendChild add
  form.appendChild button("Cancel", sha.short, proc () =
    drawRow(row)
    box.querySelector("button").focus())
  form.addEventListener("submit", proc (e: Event) =
    e.preventDefault()
    choose Choice(watch: watch, subject: $row.getAttribute("data-subject"),
                  override: Override(commit: sha, action: asking, reason: ($input.value.wellFormed).strip))
    refresh()
    box.querySelector("button").focus())
  box.appendChild form
  input.focus()

# ------------------------------------------------------------------- tray ---

proc currentPatch(): string = buildPatch(path, yaml, pending)

proc drawTray() =
  show(id("pending"), pending.len > 0)
  if pending.len == 0: saved = false
  id("pending-count").textContent =
    cstring($pending.len & " pending override" & (if pending.len == 1: "" else: "s"))
  let list = id("pending-list")
  list.textContent = ""
  for c in pending:
    capture c:
      let item = element("li", "")
      let text = element("span", "", c.watch & " ")
      text.appendChild element("code", "", c.override.commit.short)
      text.appendChild element("span", "", " " & c.subject)
      text.appendChild element("span", "reason", c.override.describe)
      item.appendChild text
      item.appendChild button("Remove", c.override.commit.short, proc () =
        remove(c.watch, c.override.commit)
        refresh())
      list.appendChild item
  show(id("saved"), saved)
  if not saved: return
  var problem = ""
  try: id("patch-command").value = currentPatch().applyCommand.cstring
  except ConfigError as e: problem = e.msg
  show(id("patch-ready"), problem.len == 0)
  show(id("patch-problem"), problem.len > 0)
  id("patch-problem").textContent = problem.cstring

proc refresh() =
  for row in rows:
    # a reason being typed is not thrown away
    let typing = editing and row.pendingFor < 0 and not row.querySelector("form").isNil
    if not typing: drawRow(row)
  drawTray()

proc reload() =
  load()
  refresh()

# ------------------------------------------------------------------ start ---

for t in toggles:
  show(t, true)
  t.addEventListener("click", proc (e: Event) =
    editing = not editing
    for t in toggles:
      t.setAttribute("aria-pressed", cstring($editing))
      t.textContent = if editing: "Done editing" else: "Edit overrides"
    refresh())
id("save").addEventListener("click", proc (e: Event) =
  saved = true
  drawTray())
id("download").addEventListener("click", proc (e: Event) =
  saveAs("forcella.patch", currentPatch().cstring))
window.addEventListener("storage", proc (e: Event) = reload())
window.addEventListener("pageshow", proc (e: Event) = reload()) # also back from another page
load()
store() # forgets what has been applied
refresh()
