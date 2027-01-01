## Edit mode of the dashboard, compiled to JavaScript and embedded by `site.nim`, which
## writes the markup used here. It interprets `model.ChoiceFlow` and `model.TrayFlow`: what
## the page does next is decided there. It writes nothing but the browser's own storage.

import std/[dom, strutils, sugar]
import yammy
import domain, model, config, patch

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
  states = newSeq[ChoiceState](rows.len) ## of each row
  asking = newSeq[OverrideAction](rows.len) ## what the form of an `Asked` row is for
  tray: TrayState
  made, refusal: string ## of the last save

# ---------------------------------------------------------------- choices ---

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
    if not (c.applied and ChoiceFlow.next(Chosen, findWritten) == Written): pending.add c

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

proc sha(i: int): string = $rows[i].getAttribute("data-sha")

proc pendingFor(i: int): int =
  for j, c in pending:
    if c.watch == watch and c.override.commit == sha(i): return j
  -1

proc describe(o: Override): string = $o.action & ": " & o.reason

proc send(i: int, event: ChoiceEvent)
proc choicesChanged()

# ------------------------------------------------------------------- rows ---

proc drawForm(i: int, box: Element) =
  let form = element("form", "")
  let label = element("label", "", if asking[i] == ignore: "Why ignore it?" else: "Where was it ported?")
  let input = element("input", "")
  for (name, value) in {"required": "", "pattern": ".*\\S.*", "title": "A reason is required", "autocomplete": "off"}:
    input.setAttribute(name.cstring, value.cstring)
  label.appendChild input
  form.appendChild label
  form.appendChild element("button", "quiet", "Add")
  form.appendChild button("Cancel", sha(i).short, proc () =
    i.send cancelReason
    box.querySelector("button").focus())
  form.addEventListener("submit", proc (e: Event) =
    e.preventDefault()
    choose Choice(watch: watch, subject: $rows[i].getAttribute("data-subject"),
                  override: Override(commit: sha(i), action: asking[i], reason: ($input.value.wellFormed).strip))
    i.send giveReason
    choicesChanged()
    box.querySelector("button").focus())
  box.appendChild form
  input.focus()

proc drawRow(i: int) =
  ## Under the subject of the commit.
  let box = rows[i].querySelector(".choice")
  box.textContent = ""
  case states[i]
  of Listed, Written: discard
  of Offered:
    for (action, text) in {ignore: "Ignore", ported: "Ported"}:
      capture action, text:
        box.appendChild button(text, sha(i).short, proc () =
          asking[i] = action
          i.send pickAction)
  of Asked: drawForm(i, box)
  of Chosen:
    box.appendChild element("span", "chip", "pending")
    box.appendChild element("span", "", pending[i.pendingFor].override.describe)
    box.appendChild button("Undo", sha(i).short, proc () =
      remove(watch, sha(i))
      choicesChanged()
      box.querySelector("button").focus())

proc drawToggles() =
  ## Offers to edit while some row can start, to stop when every row has.
  var canStart, canStop = false
  for s in states:
    if ChoiceFlow.accepts(s, startEditing): canStart = true
    if ChoiceFlow.accepts(s, stopEditing): canStop = true
  let editing = canStop and not canStart
  for t in toggles:
    t.setAttribute("aria-pressed", cstring($editing))
    t.textContent = if editing: "Done editing" else: "Edit overrides"
    t.disabled = not (canStart or canStop)

proc send(i: int, event: ChoiceEvent) =
  ## A row that stays as it is is not drawn again: a reason may be half typed there.
  let state = ChoiceFlow.next(states[i], event)
  if state == states[i]: return
  states[i] = state
  drawRow(i)
  drawToggles()

# ------------------------------------------------------------------- tray ---

proc drawList() =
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
        choicesChanged())
      list.appendChild item

proc drawTray() =
  show(id("pending"), tray != NoChoices)
  show(id("saved"), tray in {Ready, Refused})
  show(id("patch-ready"), tray == Ready)
  show(id("patch-problem"), tray == Refused)
  id("save").disabled = not TrayFlow.accepts(tray, makePatch)
  case tray
  of NoChoices, Collected: discard
  of Ready: id("patch-command").value = made.applyCommand.cstring
  of Refused: id("patch-problem").textContent = refusal.cstring

proc send(event: TrayEvent) =
  tray = TrayFlow.next(tray, event)
  drawTray()

proc save() =
  try: made = buildPatch(path, yaml, pending)
  except ConfigError as e:
    refusal = e.msg
    send refusePatch
    return
  send makePatch

proc choicesChanged() =
  for i in 0 ..< rows.len:
    i.send(if i.pendingFor >= 0: findChosen else: undoChoice)
  drawList()
  send(if pending.len > 0: changeChoices else: loseChoices)

proc reload() =
  let before = pending
  load()
  if pending != before: choicesChanged()

# ------------------------------------------------------------------ start ---

for t in toggles:
  show(t, true)
  t.addEventListener("click", proc (e: Event) =
    let event = if $t.getAttribute("aria-pressed") == "true": stopEditing else: startEditing
    for i in 0 ..< rows.len: i.send event)
id("save").addEventListener("click", proc (e: Event) = save())
id("download").addEventListener("click", proc (e: Event) = saveAs("forcella.patch", made.cstring))
window.addEventListener("storage", proc (e: Event) = reload())
window.addEventListener("pageshow", proc (e: Event) = reload()) # also back from another page
load()
store() # forgets what has been applied
choicesChanged()
drawToggles()
