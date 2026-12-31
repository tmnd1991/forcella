## What must always hold, stated independently of the code that produces it.
## These checks deliberately do not reuse `classify` or `model.Rules`.

import std/[sets, strutils]
import domain

func oneStatusEach*(s: Snapshot): seq[string] =
  ## 1. every commit of the range has exactly one status: none disappears silently
  for d, diff in s.diffs:
    if diff.total != diff.outside + diff.commits.len:
      result.add s.watch.id & ", " & $d & ": " & $diff.total & " commits in range, " &
        $(diff.outside + diff.commits.len) & " accounted for"
    var seen: HashSet[string]
    for c in diff.commits:
      if seen.containsOrIncl(c.commit.sha):
        result.add s.watch.id & ": " & c.commit.sha & " has two statuses"
      if c.status == Outside:
        result.add s.watch.id & ": " & c.commit.sha & " is outside but listed"

func missingIsUnreachable*(s: Snapshot, reachable: array[Direction, HashSet[string]]): seq[string] =
  ## 2. a Missing commit is not reachable from the destination.
  ## `reachable` comes from an independent question to git.
  for d, diff in s.diffs:
    for c in diff.commits:
      if c.status == Missing and c.commit.sha in reachable[d]:
        result.add s.watch.id & ": " & c.commit.sha & " is Missing but reachable"

func everyWatchHasAPage*(watches: openArray[Watch], paths: openArray[string]): seq[string] =
  ## 3. every configured repository has a page, even if its run failed
  for w in watches:
    if "repo/" & w.id & ".html" notin paths:
      result.add "no page for " & w.id

func promptCitesOnlyItsDiff*(prompt: string, s: Snapshot, d: Direction): seq[string] =
  ## 5. a prompt cites only commits of its own diff (and the refs that frame it)
  var known = @[s.diffs[d].baseline, s.forkTip, s.upstreamTip]
  for c in s.diffs[d].commits: known.add c.commit.sha
  # inside the data block the text is third-party data, not a citation
  var inData = false
  const Separators = {' ', '/', ',', '.', ':', '`', '(', ')', '\t'}
  # names from the configuration may look like SHAs without being citations.
  # Whole words are skipped: cutting names out of the prompt could cut a SHA
  var names: HashSet[string]
  let w = s.watch
  for name in [cloneUrl(w.fork), cloneUrl(w.upstream), w.fork, w.upstream,
               w.forkBranch, w.upstreamBranch, w.upstreamPath]:
    for word in name.split(Separators): names.incl word
  for line in prompt.splitLines:
    if line == "<commit-data>": inData = true
    elif line == "</commit-data>": inData = false
    var text = line
    if inData:
      let parts = line.splitWhitespace
      text = if parts.len > 0: parts[0] else: ""
    for word in text.split(Separators):
      if word notin names and word.len >= 12 and word.len <= 40 and word.allCharsInSet({'0'..'9', 'a'..'f'}):
        var found = false
        for sha in known:
          if sha.startsWith(word): found = true
        if not found: result.add s.watch.id & ": prompt cites unknown commit " & word
