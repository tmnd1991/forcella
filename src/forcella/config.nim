## LoadConfig and Validate: the YAML says what to watch.

import std/[sets, strutils]
import yammy
import domain

type ConfigError* = object of CatchableError

const
  IdChars = {'a'..'z', '0'..'9', '-', '_'}
  BranchChars = {'a'..'z', 'A'..'Z', '0'..'9', '-', '_', '.', '/'}

template parsed*(yaml: string, T: typedesc, issue: var string, strict: bool): untyped =
  ## yammy reads only its arguments, but its recursion hides that from the compiler. The
  ## promise is made here, around the parser alone: what calls it is still checked.
  {.cast(noSideEffect).}: yaml.fromYaml(T, issue, strict)

func parseConfig*(yaml: string): Config =
  var issue = ""
  result = yaml.parsed(Config, issue, strict = true)
  if issue.len > 0: # yammy lists every enum value, the sentinel too
    raise newException(ConfigError, issue.replace("one of: noAction, ", "one of: "))

func applyDefaults(c: Config): Config =
  result = c
  let fork = if c.defaults.forkBranch.len > 0: c.defaults.forkBranch else: "main"
  let upstream = if c.defaults.upstreamBranch.len > 0: c.defaults.upstreamBranch else: "main"
  for w in result.watches.mitems:
    if w.forkBranch.len == 0: w.forkBranch = fork
    if w.upstreamBranch.len == 0: w.upstreamBranch = upstream
    w.upstreamPath = w.upstreamPath.strip(chars = {'/'})

func isSha(s: string): bool =
  s.len in 7..40 and s.allCharsInSet({'0'..'9', 'a'..'f'})

func validBranch(b: string): bool =
  b.len > 0 and b[0] != '-' and b.allCharsInSet(BranchChars) and ".." notin b

func hasCredentials(r: string): bool =
  ## Repository URLs end up on the public dashboard.
  r.startsWith("https://") and '@' in r.substr(len("https://")).split('/')[0]

func validRepo(r: string): bool =
  r.len > 0 and r[0] != '-' and "::" notin r and # "ext::cmd" runs commands
    (r.isGithubSlug or r.startsWith("https://") or r.startsWith("/"))

func problems*(c: Config): seq[string] =
  if c.version != 1: result.add "version must be 1"
  if c.watches.len == 0: result.add "no watches"
  var ids: HashSet[string]
  for w in c.watches:
    let at = "watch '" & w.id & "': "
    if w.id.len == 0 or not w.id.allCharsInSet(IdChars):
      result.add at & "id must be made of a-z 0-9 - _"
    if ids.containsOrIncl(w.id): result.add at & "duplicate id"
    for repo in [w.fork, w.upstream]:
      if hasCredentials(repo):
        result.add at & "a repository URL must not carry credentials: use a git credential helper"
      elif not validRepo(repo):
        result.add at & "'" & repo & "' is not owner/name, an https URL or an absolute path"
    for branch in [w.forkBranch, w.upstreamBranch]:
      if not validBranch(branch): result.add at & "bad branch name '" & branch & "'"
    if w.upstreamPath.len > 0 and
        (not validBranch(w.upstreamPath) or w.upstreamPath[0] == '.'):
      result.add at & "bad upstreamPath '" & w.upstreamPath & "'"
    if w.upstreamPath.len > 0 and
        (w.baseline.forkSideFrom.len == 0 or w.baseline.upstreamSideFrom.len == 0):
      result.add at & "upstreamPath needs both baselines: a split has no common ancestor"
    for sha in [w.baseline.forkSideFrom, w.baseline.upstreamSideFrom]:
      if sha.len > 0 and not isSha(sha):
        result.add at & "baseline '" & sha & "' is not a commit SHA"
    for o in w.overrides:
      if not isSha(o.commit): result.add at & "override '" & o.commit & "' is not a commit SHA"
      if o.action == noAction:
        result.add at & "override " & o.commit & " needs an action: ignore or ported"
      if o.reason.strip.len == 0: result.add at & "override " & o.commit & " needs a reason"

func validate*(c: Config): Config =
  result = applyDefaults(c)
  let found = problems(result)
  if found.len > 0: raise newException(ConfigError, found.join("\n"))
