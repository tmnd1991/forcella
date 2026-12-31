import std/[strutils, unittest]
import forcella/[domain, config]

proc load(watch: string): Config =
  validate(parseConfig("version: 1\nwatches:\n" & watch))

proc rejection(watch: string): string =
  try:
    discard load(watch)
  except ConfigError as e:
    return e.msg

const Minimal = """
  - id: tool
    fork: me/tool
    upstream: them/tool
"""

suite "configuration":
  test "branches default to main":
    let watch = load(Minimal).watches[0]
    check watch.forkBranch == "main" and watch.upstreamBranch == "main"

  test "a misspelled key is an error, not silently ignored":
    check "upstreamBrnch" in rejection(Minimal & "    upstreamBrnch: dev\n")

  test "a split fork must say where both histories start":
    check "needs both baselines" in rejection(Minimal & "    upstreamPath: cli\n")

  test "an override must explain itself":
    check "needs a reason" in rejection(Minimal &
      "    overrides:\n      - {commit: abcdef1, action: ignore, reason: ''}\n")

  test "an override must say what it does":
    for action in ["", "action: noAction, "]:
      check "override abcdef1 needs an action" in rejection(Minimal &
        "    overrides:\n      - {commit: abcdef1, " & action & "reason: noise}\n")

  test "a misspelled action suggests only the real ones":
    check "Expected one of: ignore, ported" in rejection(Minimal &
      "    overrides:\n      - {commit: abcdef1, action: skip, reason: noise}\n")

  test "two watches cannot share an id":
    check "duplicate id" in rejection(Minimal & Minimal)

  test "repositories and branches cannot smuggle options or commands into git":
    for bad in ["fork: ext::sh", "fork: --upload-pack=x", "forkBranch: --force"]:
      let key = bad.split(':')[0]
      var watch = Minimal
      if key == "fork": watch = watch.replace("fork: me/tool", bad)
      else: watch.add "    " & bad & "\n"
      check rejection(watch) != ""

  test "a URL with credentials is refused, as it would be published":
    check "must not carry credentials" in rejection(
      Minimal.replace("me/tool", "https://me:token@example.com/tool"))
