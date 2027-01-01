## Forcella: watches forks. It observes, tells and prepares the work; it never touches them.

import std/[json, os, parseopt, strutils, times]
import forcella/[domain, model, config, pipeline, graph, views]

const Usage = """
usage: forcella <command> [options]

  run     compare every watched repository, write data/ and the site
  plan    say what run would do
  check   validate the model and the configuration
  graph   print the Mermaid diagrams of the model
  docs    write the model reference (default docs/MODEL.md)
  trace   what happened in the last run

options:
  --config=forcella.yaml  --data=data  --site=site  --cache=.cache/repos
  --out=docs/MODEL.md     --now=2026-12-31T06:00:00Z
"""

proc main(): int =
  var command = ""
  var docsOut = "docs/MODEL.md"
  var o = Options(configPath: "forcella.yaml", dataDir: "data", siteDir: "site",
                  cacheDir: ".cache/repos", now: now().utc.format("yyyy-MM-dd'T'HH:mm:ss'Z'"))
  for kind, key, val in getopt():
    case kind
    of cmdArgument: command = key
    of cmdLongOption, cmdShortOption:
      case key
      of "config": o.configPath = val
      of "data": o.dataDir = val
      of "site": o.siteDir = val
      of "cache": o.cacheDir = val
      of "out": docsOut = val
      of "now": o.now = val
      else:
        echo Usage
        return if key in ["help", "h"]: 0 else: 2
    of cmdEnd: discard

  proc loaded(): Config = validate(parseConfig(readFile(o.configPath)))

  case command
  of "run":
    let r = run(o)
    for s in r.snapshots:
      if s.state == Failed: echo s.watch.id, ": Failed: ", s.error
      else:
        echo s.watch.id, ": ", s.diffs[missingFromFork].count(Missing), " missing from fork, ",
          s.diffs[missingFromUpstream].count(Missing), " missing from upstream"
      for w in s.warnings: echo "  warning: ", w
    for v in r.violations: stderr.writeLine "invariant violated: " & v
    if r.violations.len > 0: return 1
  of "plan": stdout.write planText(loaded())
  of "check":
    let problems = modelProblems()
    if problems.len > 0:
      echo problems.join("\n")
      return 1
    echo "model ok: ", Steps.len, " steps, ", Rules.len, " rules, ",
      ChoiceFlow.len + TrayFlow.len, " edit transitions"
    echo "config ok: ", loaded().watches.len, " watch(es)"
  of "graph":
    for v in diagrams(): echo "%% ", v.title, "\n", v.mermaid
  of "docs":
    createDir(docsOut.parentDir)
    writeFile(docsOut, docsText())
  of "trace": stdout.write traceText(parseFile(o.dataDir / "trace.json"))
  else:
    echo Usage
    return if command.len == 0: 0 else: 2

when isMainModule:
  try: quit main()
  except ConfigError as e:
    stderr.writeLine "configuration error:\n" & e.msg
    quit 2
  except IOError, OSError:
    stderr.writeLine getCurrentExceptionMsg()
    quit 2
