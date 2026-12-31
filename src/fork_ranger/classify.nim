## The decision table of `model.Rules`, applied. Pure.

import std/[sets, sequtils, strutils]
import domain, model

type
  Candidate* = object
    commit*: Commit
    isMerge*: bool
    reachable*: bool
    patchId*: string ## "" for merges and empty commits

func matching(overrides: openArray[Override], sha: string): seq[Override] =
  overrides.filterIt(sha.startsWith(it.commit))

func facts*(c: Candidate, overrides: openArray[Override], destPatches: HashSet[string]): set[Fact] =
  if c.reachable: result.incl Reachable
  for o in overrides.matching(c.commit.sha):
    result.incl(if o.action == ignore: Ignored else: Ported)
  if c.isMerge: result.incl IsMerge
  if c.patchId.len > 0 and c.patchId in destPatches: result.incl SamePatch

func decide*(facts: set[Fact]): CommitStatus =
  for rule in Rules:
    if rule.fact in facts: return rule.status
  Otherwise

func classify*(baseline: string, candidates: openArray[Candidate],
               overrides: openArray[Override], destPatches: HashSet[string]): Diff =
  result = Diff(baseline: baseline, total: candidates.len)
  for c in candidates:
    let status = decide(facts(c, overrides, destPatches))
    if status == Outside:
      inc result.outside
      continue
    var reason = ""
    case status
    of Excluded:
      let o = overrides.matching(c.commit.sha)[0]
      reason = $o.action & ": " & o.reason
    of Equivalent: reason = "same patch already in the destination"
    else: discard
    result.commits.add Classified(commit: c.commit, status: status, reason: reason)

func unusedOverrides*(overrides: openArray[Override], diffs: openArray[Diff]): seq[string] =
  for o in overrides:
    var used = false
    for d in diffs:
      if d.commits.anyIt(it.commit.sha.startsWith(o.commit)): used = true
    if not used:
      result.add "override " & o.commit & " matches no commit of the diff"
