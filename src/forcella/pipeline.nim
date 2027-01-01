## The `run` interpreter: walks `model.Steps` in dependency order.
## The `case` is exhaustive: a new step without an implementation does not compile.

import std/[json, os, sequtils, sets, strutils]
import domain, model, config, git, classify, invariants, prompt, site, editor

type
  Options* = object
    configPath*, dataDir*, siteDir*, cacheDir*: string
    now*: string ## the clock is an input, so that equal inputs give equal bytes

  RunResult* = object
    snapshots*: seq[domain.Snapshot]
    violations*: seq[string]

  Range = object
    src, dst, fromSha, srcPath, dstPath, dstFrom, dstTip: string

  Work = object ## what one repository accumulates along the per-repo steps
    watch: Watch
    repo: Repo
    snapshot: domain.Snapshot
    ranges: array[Direction, Range]
    candidates: array[Direction, seq[Candidate]]
    destPatches: array[Direction, HashSet[string]]

proc advance(w: var Work, to: RepoState) =
  doAssert allowed(w.snapshot.state, to), $w.snapshot.state & " -> " & $to
  w.snapshot.state = to

proc fetch(w: var Work, o: Options) =
  w.repo = git.open(o.cacheDir, w.watch)
  w.snapshot.forkTip = w.repo.fetch("fork", w.watch.forkBranch)
  w.snapshot.upstreamTip = w.repo.fetch("upstream", w.watch.upstreamBranch)
  w.advance Fetched

proc side(repo: Repo, configured, tip, common: string): string =
  if configured.len > 0: repo.resolveBaseline(configured, tip)
  elif common.len > 0: common
  else: raise newException(GitError,
    "the histories share no commit: set both baselines in the configuration")

proc resolveBaseline(w: var Work) =
  let s = w.snapshot
  let base = w.repo.mergeBase(s.forkTip, s.upstreamTip)
  let forkFrom = w.repo.side(w.watch.baseline.forkSideFrom, s.forkTip, base)
  let upstreamFrom = w.repo.side(w.watch.baseline.upstreamSideFrom, s.upstreamTip, base)
  let path = w.watch.upstreamPath
  w.ranges[missingFromFork] = Range(src: s.upstreamTip, fromSha: upstreamFrom, srcPath: path,
                                    dst: s.forkTip, dstTip: s.forkTip, dstFrom: forkFrom)
  w.ranges[missingFromUpstream] = Range(src: s.forkTip, fromSha: forkFrom,
                                        dst: s.upstreamTip, dstTip: s.upstreamTip,
                                        dstFrom: upstreamFrom, dstPath: path)
  # without a configured baseline on the destination, look for copies further back
  let b = w.watch.baseline
  let configured: array[Direction, string] = [b.forkSideFrom, b.upstreamSideFrom]
  for d in Direction:
    if configured[d].len == 0 and base.len > 0:
      let r = w.ranges[d]
      w.ranges[d].dstFrom = w.repo.divergence(r.src, r.dst, r.fromSha)

proc listCommits(w: var Work) =
  for d in Direction:
    let r = w.ranges[d]
    var patchOf: seq[tuple[sha, patchId: string]] = w.repo.patchIds(r.src, r.fromSha, r.srcPath)
    for (listed, reachable) in w.repo.listCommits(r.src, r.dst, r.fromSha, r.srcPath):
      var c = Candidate(commit: listed.commit, isMerge: listed.parents > 1, reachable: reachable)
      for p in patchOf:
        if p.sha == c.commit.sha: c.patchId = p.patchId
      w.candidates[d].add c
    w.destPatches[d] = w.repo.patchIds(r.dstTip, r.dstFrom, r.dstPath).mapIt(it.patchId).toHashSet

proc classifyRepo(w: var Work) =
  for d in Direction:
    w.snapshot.diffs[d] = classify(w.ranges[d].fromSha, w.candidates[d],
                                   w.watch.overrides, w.destPatches[d])
  w.snapshot.warnings = unusedOverrides(w.watch.overrides, w.snapshot.diffs)
  w.advance Compared

proc check(w: Work): seq[string] =
  ## Invariants, asked independently of how the diffs were computed.
  if w.snapshot.state == Failed: return
  var reachable: array[Direction, HashSet[string]]
  for d in Direction:
    for c in w.snapshot.diffs[d].commits:
      if c.status == Missing and w.repo.mergeBase(c.commit.sha, w.ranges[d].dst) == c.commit.sha:
        reachable[d].incl c.commit.sha
    result.add promptCitesOnlyItsDiff(buildPrompt(w.snapshot, d), w.snapshot, d)
  result.add oneStatusEach(w.snapshot)
  result.add missingIsUnreachable(w.snapshot, reachable)

proc writeIfChanged(path, content: string) =
  createDir(path.parentDir)
  if not fileExists(path) or readFile(path) != content: writeFile(path, content)

proc toJson(s: domain.Snapshot): JsonNode =
  ## Diffs are keyed by direction, so that the data history reads well.
  result = %s
  var diffs = newJObject()
  for d in Direction: diffs[$d] = %s.diffs[d]
  result["diffs"] = diffs

proc saveData(o: Options, snapshots: openArray[domain.Snapshot], trace: openArray[TraceEvent]) =
  let repos = o.dataDir / "repos"
  createDir(repos)
  for path in walkFiles(repos / "*.json"):
    if not snapshots.anyIt(it.watch.id == path.splitFile.name): removeFile(path)
  for s in snapshots:
    writeIfChanged(repos / s.watch.id & ".json", pretty(s.toJson) & "\n")
  writeIfChanged(o.dataDir / "run.json", pretty(%*{"lastRun": o.now}) & "\n")
  writeIfChanged(o.dataDir / "trace.json", pretty(%trace) & "\n")

proc run*(o: Options): RunResult =
  var config: Config
  var source: Source
  var works: seq[Work]
  var pages: seq[Page]
  var trace: seq[TraceEvent]

  template perRepo(kind: StepKind, body: untyped) =
    for w {.inject.} in works.mitems:
      if w.snapshot.state == Failed: continue
      try:
        body
        trace.add TraceEvent(repo: w.watch.id, step: $kind, state: w.snapshot.state)
      except GitError, IOError, OSError:
        # one repository failing never stops the others
        w.snapshot.error = getCurrentExceptionMsg().replace(o.cacheDir.absolutePath, "<cache>")
        w.advance Failed
        trace.add TraceEvent(repo: w.watch.id, step: $kind, state: Failed, detail: w.snapshot.error)

  for step in order(Steps, Sources):
    case step.kind
    of LoadConfig:
      # git knows nothing of where an absolute path is in the repository
      source = Source(path: if o.configPath.isAbsolute: o.configPath.extractFilename else: o.configPath.normalizedPath,
                      yaml: readFile(o.configPath))
      config = parseConfig(source.yaml)
    of Validate:
      config = validate(config)
      createDir(o.cacheDir)
      for watch in config.watches:
        works.add Work(watch: watch, snapshot: domain.Snapshot(watch: watch, state: Pending))
    of Fetch:
      perRepo(step.kind): w.fetch(o)
    of ResolveBaseline:
      perRepo(step.kind): w.resolveBaseline()
    of ListCommits:
      perRepo(step.kind): w.listCommits()
    of Classify:
      perRepo(step.kind): w.classifyRepo()
    of Snapshot:
      for w in works:
        result.violations.add check(w)
        result.snapshots.add w.snapshot
      saveData(o, result.snapshots, trace)
    of BuildPages:
      pages = buildPages(result.snapshots, o.now, source)
      result.violations.add everyWatchHasAPage(config.watches, pages.mapIt(it.path))
    of WriteSite:
      removeDir(o.siteDir / "repo")
      for p in pages: writeIfChanged(o.siteDir / p.path, p.html)
      writeIfChanged(o.siteDir / ScriptPath, Script)
      for w in works.mitems: # in memory only: the saved state is the outcome of the comparison
        w.advance Published
