import std/[sets, unittest]
import fork_ranger/[domain, classify, invariants]

func candidate(sha: string, reachable = false, isMerge = false, patchId = sha): Candidate =
  Candidate(commit: Commit(sha: sha), reachable: reachable, isMerge: isMerge, patchId: patchId)

proc statusOf(c: Candidate, overrides: seq[Override] = @[],
              inDestination = initHashSet[string]()): CommitStatus =
  decide(facts(c, overrides, inDestination))

suite "how a commit is classified":
  test "a commit the destination never saw is missing":
    check statusOf(candidate("aaaaaaa1")) == Missing

  test "a commit the destination can reach is outside the diff, whatever else it is":
    check statusOf(candidate("aaaaaaa1", reachable = true, isMerge = true)) == Outside

  test "the same patch under another SHA is equivalent":
    check statusOf(candidate("aaaaaaa1", patchId = "p1"),
                   inDestination = ["p1"].toHashSet) == Equivalent

  test "a commit declared as ported in the YAML is excluded":
    let squashed = @[Override(commit: "aaaaaaa", action: ported, reason: "squashed in #1")]
    check statusOf(candidate("aaaaaaa1"), squashed) == Excluded

  test "a merge is reported as a merge":
    check statusOf(candidate("aaaaaaa1", isMerge = true, patchId = "")) == Merge

  test "no commit disappears: the diff accounts for every one of them":
    let diff = classify("base", [candidate("a"), candidate("b", reachable = true),
                                 candidate("c", isMerge = true)], [], initHashSet[string]())
    var snapshot = Snapshot()
    snapshot.diffs[missingFromFork] = diff
    check diff.total == 3
    check oneStatusEach(snapshot).len == 0

  test "an override that matches nothing is reported":
    let typo = @[Override(commit: "fffffff", action: ignore, reason: "noise")]
    check unusedOverrides(typo, [Diff()]).len == 1
