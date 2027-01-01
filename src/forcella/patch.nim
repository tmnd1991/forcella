## From the overrides chosen on the dashboard to a patch of the configuration.
## Pure, and compiled twice: to C for the tests, to JavaScript for the dashboard.

import std/[algorithm, strutils]
import yammy
import domain, config

type
  Choice* = object ## an override waiting to be written in the configuration
    watch*: string
    subject*: string ## of the commit: shown to the user, never written
    override*: Override

  Place[T] = object ## a value of the YAML and where it is written
    value: T
    found: bool
    before: int ## offset where the key or the dash ends
    start, stop: int ## offsets of the value; comments and blank lines may follow it
    col: int

  WatchPlace = object
    id: string
    overrides: Place[seq[Override]]

  ConfigPlace = object
    watches: seq[Place[WatchPlace]]

  Insertion = object
    after: int ## 0-based line of the original
    lines: seq[string]

const Context = 3

proc parseHook[T](y: var YamlParseContext, v: var Place[T]) =
  v.found = true
  v.before = y.idx
  discard y.eatSpaceAndComments
  v.start = y.idx
  v.col = y.col
  y.parseHook(v.value)
  v.stop = y.idx

func scalar(s: string): string =
  if needsQuotes(s): quoted(s) else: s

func items(choices: openArray[Choice], watch: string, col: int): seq[string] =
  for c in choices:
    if c.watch != watch: continue
    result.add ' '.repeat(col) & "- commit: " & scalar(c.override.commit)
    result.add ' '.repeat(col) & "  action: " & $c.override.action
    result.add ' '.repeat(col) & "  reason: " & scalar(c.override.reason)

func lineOf(yaml: string, offset: int): int = yaml[0 ..< offset].count('\n')

func isComment(line: string): bool = line.strip.startsWith("#")

func lastLine(yaml: string, lines: openArray[string], p: Place, commentsFrom: int): int =
  ## The last line of a value, with the comments right below it indented at least `commentsFrom`.
  var at = lineOf(yaml, p.start)
  result = at
  for line in yaml[p.start ..< p.stop].split('\n'):
    if line.strip.len > 0 and not line.isComment: result = at
    inc at
  while result + 1 < lines.len and lines[result + 1].isComment and
      lines[result + 1].indentation >= commentsFrom:
    inc result

proc insertions(yaml: string, lines: openArray[string], choices: openArray[Choice]): seq[Insertion] =
  for w in yaml.fromYaml(ConfigPlace).watches:
    let o = w.value.overrides
    if items(choices, w.value.id, 0).len == 0: continue
    result.add(
      if not o.found:
        Insertion(after: lastLine(yaml, lines, w, w.col),
                  lines: @[' '.repeat(w.col) & "overrides:"] & items(choices, w.value.id, w.col + 2))
      elif o.value.len == 0: # a bare `overrides:`
        Insertion(after: lineOf(yaml, o.before), lines: items(choices, w.value.id, w.col + 2))
      else:
        Insertion(after: lastLine(yaml, lines, o, max(o.col, w.col + 1)),
                  lines: items(choices, w.value.id, o.col)))
  result.sort(proc (a, b: Insertion): int = cmp(a.after, b.after))

type Edit = object ## one line of the diff
  sign: char
  text: string ## with its line ending, if it has one

func edits(lines: openArray[string], insertions: openArray[Insertion]): seq[Edit] =
  for i, line in lines:
    var added: seq[string]
    for ins in insertions:
      if ins.after == i: added.add ins.lines
    if added.len > 0 and not line.endsWith('\n'):
      # the last line has to gain a newline
      result.add [Edit(sign: '-', text: line), Edit(sign: '+', text: line & "\n")]
    else: result.add Edit(sign: ' ', text: line)
    let eol = if line.endsWith("\r\n"): "\r\n" else: "\n"
    for a in added: result.add Edit(sign: '+', text: a & eol)

func patched(edits: openArray[Edit]): string =
  for e in edits:
    if e.sign != '-': result.add e.text

func unifiedDiff(path: string, edits: openArray[Edit]): string =
  result = "--- a/" & path & "\n+++ b/" & path & "\n"
  var shown = newSeq[bool](edits.len)
  for i, e in edits:
    if e.sign != ' ':
      for j in max(0, i - Context) .. min(edits.high, i + Context): shown[j] = true
  var i, oldLine, newLine = 0 # lines before edits[i]
  while i < edits.len:
    var body = ""
    var olds, news = 0
    while i < edits.len and shown[i]:
      let e = edits[i]
      body.add e.sign & e.text
      if not e.text.endsWith('\n'): body.add "\n\\ No newline at end of file\n"
      if e.sign != '+': inc olds
      if e.sign != '-': inc news
      inc i
    if body.len > 0:
      result.add "@@ -" & $(oldLine + 1) & "," & $olds & " +" & $(newLine + 1) & "," & $news & " @@\n" & body
      oldLine += olds
      newLine += news
    else: # no change before the next hunk
      inc oldLine
      inc newLine
      inc i

func contains*(w: Watch, sha: string): bool =
  ## Whether the configuration already has an override for this commit.
  for o in w.overrides:
    if sha.startsWith(o.commit): return true

proc buildPatch*(path, yaml: string, choices: openArray[Choice]): string =
  ## A patch of `yaml` that only inserts lines. Raises `ConfigError` rather than give one
  ## whose result is not the old configuration plus exactly `choices`.
  let old = parseConfig(yaml)
  var expected = old
  for c in choices:
    var found = false
    for w in expected.watches.mitems:
      if w.id == c.watch:
        found = true
        if c.override.commit in w:
          raise newException(ConfigError, "watch '" & w.id & "' already overrides " & c.override.commit)
        w.overrides.add c.override
    if not found: raise newException(ConfigError, "watch '" & c.watch & "' is not in " & path)
  discard validate(expected)
  let lines = block:
    var all = yaml.split('\n')
    for i in 0 ..< all.high: all[i].add '\n'
    if all[^1].len == 0: all.setLen(all.len - 1)
    all
  let diff = edits(lines, insertions(yaml, lines, choices))
  let outcome = try: parseConfig(patched(diff)) except ConfigError: Config()
  if outcome != expected:
    raise newException(ConfigError, "the overrides in " & path &
      " are not written one key per line, so lines cannot just be inserted: edit it by hand")
  unifiedDiff(path, diff)

func applyCommand*(patch: string): string =
  ## Every line of a patch starts with a sign, so none can close the here-document.
  "git apply <<'EOF'\n" & patch & "EOF"
