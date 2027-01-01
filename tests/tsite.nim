import std/[strutils, unittest]
import forcella/[domain, site, editor]

const Hostile = "<img src=https://evil.example/x onerror=alert(1)>"

proc html(s: Snapshot, path: string): string =
  for page in buildPages([s], "2026-12-31T14:31:29Z", Source(path: "forcella.yaml", yaml: "# </script>" & Hostile)):
    if page.path == path: return page.html

proc compared(status = Missing): Snapshot =
  result = Snapshot(state: Compared, warnings: @[Hostile],
                    watch: Watch(id: "tool", fork: "me/tool", upstream: "them/tool"))
  result.diffs[missingFromFork] = Diff(total: 1, commits: @[Classified(status: status, reason: Hostile,
    commit: Commit(sha: "abc1234", author: Hostile, date: Hostile, subject: Hostile))])

suite "the dashboard":
  test "text written by third parties is never markup":
    for status in [Missing, Excluded]:
      for path in ["index.html", "repo/tool.html"]:
        check "<img" notin html(compared(status), path)

  test "the index links each count to its section of the fork page":
    let target = "missing-from-fork"
    check "href=\"repo/tool.html#" & target & "\"" in html(compared(), "index.html")
    check "id=\"" & target & "\"" in html(compared(), "repo/tool.html")

  test "only missing commits can be overridden":
    check "data-sha=\"abc1234\"" in html(compared(), "repo/tool.html")
    check "data-sha" notin html(compared(Excluded), "repo/tool.html")

  test "the configuration cannot close the element that carries it":
    for path in ["index.html", "repo/tool.html"]:
      check "# </script>" notin html(compared(), path)

  test "a failed watch is not shown as in sync":
    let failed = Snapshot(state: Failed, error: "no such branch", watch: Watch(id: "tool"))
    let index = html(failed, "index.html")
    check "no such branch" in index
    check "In sync" notin index

  test "the last run is readable by people and by machines":
    let index = html(compared(), "index.html")
    check "datetime=\"2026-12-31T14:31:29Z\"" in index
    check "31 December 2026, 14:31 UTC" in index
