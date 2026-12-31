## A prompt is data too: sections from the model, filled from a snapshot. Pure.

import std/[json, sequtils, strutils, unicode]
import domain, model

const SubjectLimit = 200

func quoted*(subject: string): string =
  ## Third-party text, made unable to close the data block or to span lines.
  var s = subject
  if s.validateUtf8 >= 0: s = "(subject is not valid UTF-8)"
  if s.runeLen > SubjectLimit: s = s.runeSubStr(0, SubjectLimit) & "…"
  var safe = ""
  for r in s.runes:
    let c = r.int
    # controls, bidi overrides, zero-width and tag characters
    if c < 32 or c in 0x7F..0x9F or c in 0x200B..0x200F or c in 0x2028..0x202E or
        c in 0x2060..0x2069 or c == 0xFEFF or c in 0xE0000..0xE007F:
      safe.add ' '
    else: safe.add $r
  ($(%safe)).replace("<", "\\u003c").replace(">", "\\u003e").replace("`", "\\u0060")

func missing*(diff: Diff): seq[Classified] =
  diff.commits.filterIt(it.status == Missing)

func context(s: Snapshot, d: Direction): seq[string] =
  let w = s.watch
  let tip = if d == missingFromFork: s.upstreamTip else: s.forkTip
  result = @[
    "- Fork: " & cloneUrl(w.fork) & " (branch " & w.forkBranch & ")",
    "- Upstream: " & cloneUrl(w.upstream) & " (branch " & w.upstreamBranch & ")",
    "- Commits come from " & w.source(d) & ", from baseline " & s.diffs[d].baseline &
      " to " & tip & "."]
  let other = if d == missingFromFork: "upstream" else: "fork"
  result.add "- Work in a clone of the " & (if d == missingFromFork: "fork" else: "upstream") &
    ". First fetch the other side: git remote add source-" & other & " " &
    cloneUrl(w.source(d)) & " && git fetch source-" & other & " " & w.sourceBranch(d)
  if w.upstreamPath.len > 0:
    result.add "- The fork is a split of the upstream directory `" & w.upstreamPath &
      "/`: paths differ and there is no shared history."
    result.add(
      if d == missingFromFork:
        "  Port a commit with: git format-patch -1 --relative=" & w.upstreamPath &
          "/ --stdout <sha> | git am -3"
      else:
        "  Port a commit with: git format-patch -1 --stdout <sha> | git am -3 --directory=" &
          w.upstreamPath)

func commitLines(s: Snapshot, d: Direction): seq[string] =
  let w = s.watch
  let diff = s.diffs[d]
  let wanted = diff.missing
  if wanted.len > InlineCommitLimit:
    let tip = if d == missingFromFork: s.upstreamTip else: s.forkTip
    let other = if d == missingFromFork: s.forkTip else: s.upstreamTip
    # --full-history: the same commits the program counted, side branches included
    var cmd = "git log --full-history --topo-order --no-merges --reverse --oneline " & diff.baseline & ".." & tip
    if w.upstreamPath.len == 0: cmd.add " ^" & other
    elif d == missingFromFork: cmd.add " -- " & w.upstreamPath
    result = @[DataOutputNotice, "",
               $wanted.len & " commits are missing: too many to list. List them with:", "",
               "    " & cmd, ""]
    let skip = diff.commits.filterIt(it.status in {Excluded, Equivalent})
    if skip.len > 0:
      result.add "Skip these, already handled: " &
        skip.mapIt(it.commit.sha.short).join(", ") & "."
    return
  result = @[DataNotice, "", "<commit-data>"]
  for c in wanted:
    var line = c.commit.sha.short & " " & quoted(c.commit.subject)
    let url = commitUrl(w.source(d), c.commit.sha)
    if url.len > 0: line.add " " & url
    result.add line
  result.add "</commit-data>"

func buildPrompt*(s: Snapshot, d: Direction): string =
  ## "" when there is nothing to do.
  if s.diffs[d].missing.len == 0: return ""
  let t = Prompts[d]
  var lines = @["# " & t.title]
  for section in t.sections:
    lines.add ""
    lines.add "## " & $section.kind
    if section.text.len > 0: lines.add section.text
    case section.kind
    of Context: lines.add context(s, d)
    of Commits: lines.add commitLines(s, d)
    of Goal, Constraints, DoneWhen: discard
  lines.join("\n") & "\n"
