import std/[os, osproc, strutils, unittest]
import forcella/[config, domain, invariants, patch]
import repos

const
  A = 'a'.repeat(40)
  B = 'b'.repeat(40)
  Plain = """
version: 1
watches:
  - id: one # the first
    fork: me/one
    upstream: them/one

  # about two
  - id: two
    fork: me/two
    upstream: them/two
    overrides:
      # squashed
      - commit: abcdef1
        action: ported
        reason: in #1 # a note
"""

func choice(watch, sha: string, reason = "noise", action = ignore): Choice =
  Choice(watch: watch, override: Override(commit: sha, action: action, reason: reason))

proc applied(yaml: string, choices: openArray[Choice], viaShell = false): string =
  ## What `git apply` makes of the patch.
  let box = sandbox()
  defer: removeDir(box)
  writeFile(box / "forcella.yaml", yaml)
  let patch = buildPatch("forcella.yaml", yaml, choices)
  writeFile(box / "o.patch", patch)
  writeFile(box / "apply.sh", applyCommand(patch))
  let (output, code) = execCmdEx(if viaShell: "sh apply.sh" else: "git apply o.patch", workingDir = box)
  doAssert code == 0, output & patch
  readFile(box / "forcella.yaml")

proc checkAdds(yaml: string, choices: varargs[Choice]) =
  ## The old configuration plus exactly the choices, and every old line still there, in order.
  var expected = parseConfig(yaml)
  for c in choices:
    for w in expected.watches.mitems:
      if w.id == c.watch: w.overrides.add c.override
  let after = applied(yaml, choices)
  check parseConfig(after) == expected
  let lines = after.splitLines
  var at = 0
  for line in yaml.splitLines:
    while at < lines.len and lines[at] != line: inc at
    check at < lines.len
    inc at

func without(c: Config, watch: int): Config =
  result = c
  result.watches[watch].overrides.setLen 0

proc rejection(yaml: string, choices: varargs[Choice]): string =
  try: discard buildPatch("forcella.yaml", yaml, choices)
  except ConfigError as e: return e.msg

suite "the patch of the configuration":
  test "overrides are added to watches with and without some already":
    checkAdds(Plain, choice("one", A))
    checkAdds(Plain, choice("two", A, action = ported))
    checkAdds(Plain, choice("two", A), choice("one", B), choice("one", A))

  test "the result reads as if written by hand":
    check applied(Plain, [choice("one", A, "only for them")]) == Plain.replace("upstream: them/one\n",
      "upstream: them/one\n    overrides:\n      - commit: " & A &
      "\n        action: ignore\n        reason: only for them\n")

  test "the configuration of this repository can be patched":
    let yaml = readFile(currentSourcePath().parentDir.parentDir / "forcella.yaml")
    for w in parseConfig(yaml).watches: checkAdds(yaml, choice(w.id, A), choice(w.id, B))

  test "any reason survives, also through the shell":
    for reason in ["a: b", "- x", "it's \"quoted\" \\ $HOME `id` $(id) !!", "# no comment", "x # y", "null",
                   "12", "EOF", "perché 🏔", "two\nlines\n", "\ttab\r", "a\x01\u2028\u0085", "'", "{a}", "x:"]:
      checkAdds(Plain, choice("one", A, reason), choice("two", A, reason))
      check parseConfig(applied(Plain, [choice("one", A, reason)], viaShell = true)).watches[0].overrides[0].reason == reason

  test "other layouts":
    let bare = "version: 1\nwatches:\n- fork: me/x\n  overrides: # none yet\n  id: 'x'\n  upstream: them/x\n"
    checkAdds(bare, choice("x", A))
    # items at the indentation of their key, which is not the last one
    checkAdds(bare.replace("none yet\n", "some\n  - commit: abcdef1\n    action: ignore\n    reason: |\n      a\n      # b\n  # key\n"),
              choice("x", A))
    checkAdds(bare.replace("\n", "\r\n"), choice("x", A))
    checkAdds(Plain & "\n\n# the end\n", choice("two", A))
    checkAdds(Plain.replace("me/one", "me/one\n    overrides:\n      - {commit: abcdef1, action: ignore, reason: x}"),
              choice("one", A))

  test "a file without a final newline":
    checkAdds(Plain.strip, choice("two", A))
    checkAdds(Plain.strip, choice("one", A))
    checkAdds(Plain & "# end", choice("two", A))

  test "a layout where lines cannot be inserted is refused, not broken":
    for empty in ["[]", "null", "[{commit: abcdef1, action: ignore, reason: x}]"]:
      check "by hand" in rejection(Plain.replace("me/one", "me/one\n    overrides: " & empty), choice("one", A))
    check "by hand" in rejection("version: 1\nwatches: [{id: x, fork: me/x, upstream: them/x}]\n", choice("x", A))

  test "the invariants catch a patch that does something else":
    let old = parseConfig(Plain)
    let chosen = choice("one", A)
    var good = old
    good.watches[0].overrides.add chosen.override
    check patchAddsExactly(old, good, [chosen]).len == 0
    check patchAddsExactly(old, old, [chosen]).len > 0
    check patchAddsExactly(old, good, []).len > 0
    check patchAddsExactly(old, good.without(1), [chosen]).len > 0
    good.watches[1].fork = "me/other"
    check patchAddsExactly(old, good, [chosen]).len > 0
    check patchKeepsEveryLine("a\n# b\nc", "a\nc").len == 1
    check patchKeepsEveryLine("a\n# b\nc", "a\n# b\nnew\nc\n").len == 0

  test "a choice that makes no valid override is refused":
    check "needs a reason" in rejection(Plain, choice("one", A, "  "))
    check "needs an action" in rejection(Plain, choice("one", A, action = noAction))
    check "not a commit SHA" in rejection(Plain, choice("one", "HEAD"))
    check "already overrides" in rejection(Plain, choice("two", "abcdef1" & '0'.repeat(33)))
    check "not in forcella.yaml" in rejection(Plain, choice("three", A))
