import std/[os, sequtils, strutils, unittest]
import forcella/[domain, pipeline]
import repos

proc yaml(upstream, fork: string, extra = ""): string =
  "version: 1\nwatches:\n  - id: tool\n    upstream: " & upstream &
    "\n    fork: " & fork & "\n" & extra

func subjects(s: Snapshot, d: Direction, status = Missing): seq[string] =
  s.diffs[d].commits.filterIt(it.status == status).mapIt(it.commit.subject)

suite "a run over real repositories":
  setup:
    let box = sandbox()
    let upstream = newRepo(box / "upstream")
    discard upstream.commit("base.txt", "base\n")
    let fork = clone(upstream, box / "fork")
  teardown:
    removeDir(box)

  test "both directions, with a cherry-pick recognised as equivalent":
    discard fork.commit("feature.txt", "mine\n")
    let fix = upstream.commit("fix.txt", "fix\n")
    discard upstream.commit("news.txt", "news\n")
    discard fork.git("fetch", "-q", "origin")
    discard fork.git("cherry-pick", fix)

    let r = runWith(box, yaml(upstream, fork))

    check r.violations == newSeq[string]()
    check r.snapshots[0].subjects(missingFromFork) == @["change news.txt"]
    check r.snapshots[0].subjects(missingFromFork, Equivalent) == @["change fix.txt"]
    check r.snapshots[0].subjects(missingFromUpstream) == @["change feature.txt"]

  test "a patch differing only in indentation is not equivalent":
    discard fork.commit("code.py", "  run()\n")
    discard upstream.commit("code.py", "    run()\n")

    let r = runWith(box, yaml(upstream, fork))

    check r.snapshots[0].subjects(missingFromFork) == @["change code.py"]

  test "a cherry-pick landing at other line numbers is still equivalent":
    let lines = toSeq(1 .. 20).mapIt($it).join("\n") & "\n"
    discard upstream.commit("list.txt", lines)
    discard fork.git("pull", "-q")
    discard fork.commit("list.txt", "new\nnew\n" & lines)
    let fix = upstream.commit("list.txt", lines.replace("15\n", "fifteen\n"))
    discard fork.git("fetch", "-q", "origin")
    discard fork.git("cherry-pick", fix)

    let r = runWith(box, yaml(upstream, fork))

    check r.snapshots[0].subjects(missingFromFork) == newSeq[string]()

  test "a control character in an author name does not shift the fields":
    discard upstream.git("commit", "-q", "--allow-empty", "-m", "odd",
                         "--author=a\x1fb <a@example.com>")

    let commit = runWith(box, yaml(upstream, fork)).snapshots[0].diffs[missingFromFork].commits[0].commit

    check commit.author == "a\x1fb"
    check commit.subject == "odd"

  test "a commit upstream already copied stays equivalent after the fork merges upstream":
    discard fork.commit("feature.txt", "mine\n")
    discard upstream.git("fetch", "-q", fork, "main")
    discard upstream.commit("other.txt", "other\n")
    discard upstream.git("cherry-pick", "FETCH_HEAD")
    discard fork.git("pull", "-q", "--no-rebase", "--no-edit", "origin", "main")

    let r = runWith(box, yaml(upstream, fork))

    check r.snapshots[0].subjects(missingFromUpstream) == newSeq[string]()
    check r.snapshots[0].subjects(missingFromUpstream, Equivalent) == @["change feature.txt"]

  test "a followed branch can be renamed under its old name between runs":
    discard fork.git("branch", "release")
    let watch = yaml(upstream, fork, "    forkBranch: release\n")
    discard runWith(box, watch)
    discard fork.git("branch", "-m", "release", "tmp")
    discard fork.git("branch", "-m", "tmp", "release/1.0")

    let r = runWith(box, watch.replace("forkBranch: release", "forkBranch: release/1.0"))

    check r.snapshots[0].state == Compared

  test "a fork split from an upstream directory matches commits by relative path":
    let base = upstream.commit("cli/main.go", "one\n")
    let split = newRepo(box / "split")
    let splitBase = split.commit("main.go", "one\n")
    discard upstream.commit("cli/main.go", "one\ntwo\n")
    discard upstream.commit("core/server.go", "not the cli\n")
    discard upstream.commit("cli/help.go", "help\n")
    discard split.commit("main.go", "one\ntwo\n")

    let r = runWith(box, yaml(upstream, split,
      "    upstreamPath: cli\n    baseline: {forkSideFrom: " & splitBase &
      ", upstreamSideFrom: " & base & "}\n"))

    check r.violations == newSeq[string]()
    check r.snapshots[0].subjects(missingFromFork) == @["change cli/help.go"]
    check r.snapshots[0].subjects(missingFromUpstream) == newSeq[string]()

  test "a failing repository does not stop the others and gets a page with the reason":
    let r = runWith(box, yaml(upstream, fork) &
      "  - id: gone\n    upstream: " & upstream & "\n    fork: " & box / "nowhere" & "\n")

    check r.snapshots.mapIt(it.state) == @[Compared, Failed]
    check "could not be compared" in readFile(box / "site" / "repo" / "gone.html")

  test "a baseline erased by a force push fails instead of falling back":
    let baseline = upstream.commit("old.txt", "old\n")
    discard upstream.git("reset", "-q", "--hard", "HEAD~1")
    discard upstream.commit("new.txt", "new\n")

    let r = runWith(box, yaml(upstream, fork,
      "    baseline: {upstreamSideFrom: " & baseline & "}\n"))

    check r.snapshots[0].state == Failed
    check "force push" in r.snapshots[0].error

  test "the same inputs give the same bytes":
    discard upstream.commit("news.txt", "news\n")
    proc outputs(): seq[string] =
      discard runWith(box, yaml(upstream, fork))
      for path in ["data/repos/tool.json", "data/run.json", "data/trace.json",
                   "site/index.html", "site/repo/tool.html"]:
        result.add readFile(box / path)
    let first = outputs()

    check outputs() == first

  test "data of a repository removed from the configuration is deleted":
    discard runWith(box, yaml(upstream, fork))
    discard runWith(box, yaml(upstream, fork).replace("id: tool", "id: renamed"))

    check not fileExists(box / "data" / "repos" / "tool.json")
