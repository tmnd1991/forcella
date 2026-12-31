## The git leaf: the only module that talks to repositories. It never pushes.

import std/[os, osproc, sets, streams, strutils, tempfiles]
import domain

type
  GitError* = object of CatchableError

  Repo* = object
    dir*: string ## bare, blobless clone used as a cache

  Listed* = object
    commit*: Commit
    parents*: int

const Settings = [ # keep patch-ids independent from the user's git config
  "-c", "diff.algorithm=myers", "-c", "diff.renames=false", "-c", "diff.noprefix=false",
  "-c", "diff.mnemonicPrefix=false", "-c", "diff.context=3", "-c", "log.showSignature=false",
  "-c", "i18n.logOutputEncoding=utf-8", "-c", "core.quotePath=true"]

proc command(dir: string, args: openArray[string]): string =
  result = "git --git-dir=" & quoteShell(absolutePath(dir))
  for a in Settings: result.add " " & quoteShell(a)
  for a in args: result.add " " & quoteShell(a)

proc sh(cmd: string, workDir: string): string =
  ## Runs a shell pipeline, stdout and stderr in files so no pipe can fill up.
  let tmp = createTempDir("forcella", "")
  defer: removeDir(tmp)
  let out0 = tmp / "out"
  let err = tmp / "err"
  let p = startProcess("{ " & cmd & "; } >" & quoteShell(out0) & " 2>" & quoteShell(err),
                       workingDir = workDir, options = {poEvalCommand, poUsePath})
  p.inputStream.close()
  let code = p.waitForExit()
  p.close()
  if code != 0:
    let message = readFile(err).strip.replace(workDir, "<clone>")
    raise newException(GitError, message)
  readFile(out0)

proc run(r: Repo, args: varargs[string]): string =
  sh(command(r.dir, args), r.dir)

proc open*(cacheDir: string, w: Watch): Repo =
  result = Repo(dir: cacheDir / w.id & ".git")
  if not fileExists(result.dir / "HEAD"):
    createDir(result.dir)
    discard result.run("init", "--bare", "--quiet")
  for (name, repo) in [("fork", w.fork), ("upstream", w.upstream)]:
    let remotes = result.run("remote").splitLines
    if name in remotes: discard result.run("remote", "set-url", name, cloneUrl(repo))
    else: discard result.run("remote", "add", name, cloneUrl(repo))

proc fetch*(r: Repo, remote, branch: string): string =
  ## Fetches one branch and returns its tip. Fails if the branch is gone.
  let reference = "refs/remotes/" & remote & "/" & branch
  # drop cached refs: a branch renamed to `old/new` would collide with `old`
  for stale in r.run("for-each-ref", "--format=%(refname)", "refs/remotes/" & remote).splitLines:
    if stale.len > 0: discard r.run("update-ref", "-d", stale)
  discard r.run("fetch", "--quiet", "--no-tags", "--filter=blob:none", remote,
                "+refs/heads/" & branch & ":" & reference)
  r.run("rev-parse", "--verify", reference).strip

proc mergeBase*(r: Repo, a, b: string): string =
  ## "" when the two histories share nothing.
  try: r.run("merge-base", a, b).strip
  except GitError: ""

proc divergence*(r: Repo, src, dst, fromSha: string): string =
  ## Where the source-only commits forked off. A copy of any of them in `dst` is newer
  ## than this, even if a later merge has moved the common ancestor past it.
  var boundaries: seq[string]
  for line in r.run("rev-list", "--boundary", src, "^" & fromSha, "^" & dst).splitLines:
    if line.startsWith("-"): boundaries.add line[1 .. ^1]
  if boundaries.len == 0: return fromSha
  try: r.run(@["merge-base", "--octopus"] & boundaries).strip
  except GitError: fromSha

proc resolveBaseline*(r: Repo, configured, tip: string): string =
  ## A configured baseline must still be in the history: no silent fallback.
  try:
    result = r.run("rev-parse", "--verify", "--quiet", configured & "^{commit}").strip
    discard r.run("merge-base", "--is-ancestor", result, tip)
  except GitError:
    raise newException(GitError, "configured baseline " & configured &
      " is not in the history of the branch (force push?)")

proc under(path: string): seq[string] =
  if path.len > 0: @["--", path] else: @["--"]

proc listCommits*(r: Repo, src, dst, fromSha, path: string): seq[tuple[c: Listed, reachable: bool]] =
  ## The commits of `src` after `fromSha` (touching `path`, if given), oldest first,
  ## each with whether `dst` can already reach it.
  let range = @["--topo-order", "--reverse", "--full-history", src, "^" & fromSha]
  let onlySrc = r.run(@["rev-list"] & range & @["^" & dst] & under(path)).splitLines.toHashSet
  let raw = r.run(@["log", "-z", "--format=%H%x00%P%x00%an%x00%aI%x00%s"] & range & under(path))
  let fields = raw.split('\0') # git allows any other byte in a name or a subject
  for i in countup(0, fields.len - 5, 5):
    let f = fields[i ..< i + 5]
    let listed = Listed(
      commit: Commit(sha: f[0], author: f[2], date: f[3], subject: f[4]),
      parents: f[1].splitWhitespace.len)
    result.add (listed, f[0] notin onlySrc)

proc patchIds*(r: Repo, tip, fromSha, path: string): seq[tuple[sha, patchId: string]] =
  ## patch-id of every non-merge commit in `fromSha..tip`. With `path`, paths are made
  ## relative to it, so that a commit of a split fork matches its upstream original.
  var args = @["log", "--no-merges", "--full-history", "--patch", "--full-index", "--no-ext-diff",
               "--no-textconv", "--format=commit %H"]
  if path.len > 0: args.add "--relative=" & path & "/"
  args.add @[tip, "^" & fromSha]
  args.add under(path)
  # `git log` writes to a file first so that its failure is not hidden by the pipe
  let tmp = createTempDir("forcella", "")
  defer: removeDir(tmp)
  let patches = quoteShell(tmp / "patches")
  let output = sh(command(r.dir, args) & " >" & patches & " && " &
                  command(r.dir, ["patch-id", "--verbatim"]) & " <" & patches, r.dir)
  for line in output.splitLines:
    let f = line.splitWhitespace
    if f.len == 2: result.add (sha: f[1], patchId: f[0])
