## The values that flow through the pipeline. No behaviour with effects lives here.

import std/strutils

type
  Direction* = enum
    missingFromFork = "missing from fork"
    missingFromUpstream = "missing from upstream"

  RepoState* = enum
    Pending, Fetched, Compared, Published, Failed

  CommitStatus* = enum
    Outside   ## already reachable from the destination: not part of the diff
    Excluded  ## ignored, or declared as already ported, in the YAML
    Merge
    Equivalent ## same patch-id in the destination
    Missing

  OverrideAction* = enum
    noAction, ignore, ported ## `noAction`: left out of the YAML, refused by `problems`

  Override* = object
    commit*: string
    action*: OverrideAction
    reason*: string

  Choice* = object ## an override chosen on the dashboard, not yet in the configuration
    watch*: string
    subject*: string ## of the commit: shown to the user, never written
    override*: Override

  Baseline* = object
    forkSideFrom*: string
    upstreamSideFrom*: string

  Watch* = object
    id*: string
    fork*: string     ## "owner/name" on GitHub, a URL or a local path
    upstream*: string
    forkBranch*: string
    upstreamBranch*: string
    upstreamPath*: string ## set when the fork is a split of this upstream directory
    baseline*: Baseline
    overrides*: seq[Override]

  Defaults* = object
    forkBranch*: string
    upstreamBranch*: string

  Config* = object
    version*: int
    defaults*: Defaults
    watches*: seq[Watch]

  Commit* = object
    sha*: string
    author*: string
    date*: string
    subject*: string

  Classified* = object
    commit*: Commit
    status*: CommitStatus
    reason*: string

  Diff* = object
    baseline*: string      ## commit of the source side where the range starts
    total*: int            ## commits in the range, `outside` included
    outside*: int
    commits*: seq[Classified] ## every commit of the range that is not `Outside`

  Snapshot* = object
    watch*: Watch
    state*: RepoState
    error*: string
    forkTip*: string
    upstreamTip*: string
    diffs*: array[Direction, Diff]
    warnings*: seq[string]

  TraceEvent* = object
    repo*: string
    step*: string
    state*: RepoState
    detail*: string

func isGithubSlug*(repo: string): bool =
  let parts = repo.split('/')
  parts.len == 2 and parts[0].len > 0 and parts[1].len > 0 and
    parts[0][0] notin {'.', '-', '~'} and
    repo.allCharsInSet({'a'..'z', 'A'..'Z', '0'..'9', '-', '_', '.', '/'})

func webUrl*(repo: string): string =
  ## The page of a repository, or "" when it has none (a local path).
  if repo.isGithubSlug: "https://github.com/" & repo
  elif repo.startsWith("https://"):
    var url = repo.strip(leading = false, chars = {'/'})
    url.removeSuffix(".git")
    url
  else: ""

func cloneUrl*(repo: string): string =
  if repo.isGithubSlug: "https://github.com/" & repo & ".git" else: repo

func commitUrl*(repo, sha: string): string =
  let web = webUrl(repo)
  if web.len > 0: web & "/commit/" & sha else: ""

func short*(sha: string): string =
  sha[0 ..< min(12, sha.len)]

func count*(diff: Diff, status: CommitStatus): int =
  if status == Outside: return diff.outside
  for c in diff.commits:
    if c.status == status: inc result

func source*(w: Watch, d: Direction): string =
  if d == missingFromFork: w.upstream else: w.fork

func sourceBranch*(w: Watch, d: Direction): string =
  if d == missingFromFork: w.upstreamBranch else: w.forkBranch

func destination*(w: Watch, d: Direction): string =
  if d == missingFromFork: w.fork else: w.upstream

func destinationBranch*(w: Watch, d: Direction): string =
  if d == missingFromFork: w.forkBranch else: w.upstreamBranch
