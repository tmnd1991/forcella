## Small real git repositories for the end-to-end tests.

import std/[json, os, osproc, strutils, tempfiles]
import fork_ranger/pipeline

proc git*(dir: string, args: varargs[string]): string =
  var command = "git -C " & quoteShell(dir) &
    " -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false"
  for a in args: command.add " " & quoteShell(a)
  let (output, code) = execCmdEx(command)
  doAssert code == 0, command & "\n" & output
  output.strip

proc commit*(dir, file, content: string): string =
  createDir(parentDir(dir / file))
  writeFile(dir / file, content)
  discard git(dir, "add", "-A")
  discard git(dir, "commit", "-qm", "change " & file)
  git(dir, "rev-parse", "HEAD")

proc newRepo*(path: string): string =
  createDir(path)
  discard git(path, "init", "-q", "-b", "main")
  # let the tool make blobless clones of a local repository
  discard git(path, "config", "uploadpack.allowFilter", "true")
  path

proc clone*(src, path: string): string =
  discard git(parentDir(path), "clone", "-q", src, path)
  discard git(path, "config", "uploadpack.allowFilter", "true")
  path

proc sandbox*(): string = createTempDir("fork-ranger-test", "")

proc runWith*(box, yaml: string, now = "2026-01-01T00:00:00Z"): RunResult =
  writeFile(box / "config.yaml", yaml)
  run(Options(configPath: box / "config.yaml", dataDir: box / "data",
              siteDir: box / "site", cacheDir: box / "cache", now: now))

proc saved*(box, id: string): JsonNode =
  parseFile(box / "data" / "repos" / id & ".json")
