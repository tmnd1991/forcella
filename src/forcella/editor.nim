## The edit mode as the site has it: the markup, and `edit.nim` compiled to JavaScript
## together with the program, so the two cannot drift apart.

import std/[compilesettings, json, os, strutils, strformat]
import theme

type Source* = object ## the configuration a run started from
  path*: string ## relative to the root of the repository
  yaml*: string

const ScriptPath* = "edit.js" ## one file for all pages: it is too big to be in each

const Script* = static:
  let here = currentSourcePath().parentDir
  let target = querySetting(SingleValueSetting.nimcacheDir) / "edit.js"
  # the same dependencies as this program, wherever nimble has put them
  var command = getCurrentCompilerExe().quoteShell & " js -d:release --hints:off --noNimblePath" &
    " --nimcache:" & quoteShell(target.parentDir / "edit") & " -o:" & quoteShell(target)
  for path in querySettingSeq(MultipleValueSetting.searchPaths) & querySettingSeq(MultipleValueSetting.lazyPaths):
    command.add " --path:" & quoteShell(path)
  let (output, code) = gorgeEx(command & " " & quoteShell(here / "edit.nim"))
  doAssert code == 0, output
  staticRead(target)

func editor*(source: Source, root: string, watch = ""): string =
  ## The pending overrides of every watch, and how to save them. Hidden until there are some.
  ## `root` leads from the page to the root of the site.
  let data = $ %*{"path": source.path, "yaml": source.yaml}
  fmt"""<section class="tray" id="pending" aria-label="Pending overrides" hidden>
<div class="tray-bar"><details><summary id="pending-count"></summary><ul id="pending-list"></ul></details><button id="save" type="button">Save</button></div>
<div id="saved" hidden><p class="bad" id="patch-problem" role="alert" hidden></p>
<div id="patch-ready"><p>Apply this patch at the root of your clone, commit and push. It is made for the <code>{esc source.path}</code> of the last run: if the file has changed since, git may reject it.</p>
<div class="act"><button id="download" type="button">Download .patch</button><button type="button" data-copy="patch-command">Copy git apply command</button>
<details><summary>Show command</summary><textarea id="patch-command" aria-label="Command that applies the patch" readonly></textarea></details></div></div></div>
</section>
<script type="application/json" id="config" data-watch="{esc watch}">{data.replace("<", "\\u003c")}</script>
<script src="{root}{ScriptPath}" defer></script>
"""
