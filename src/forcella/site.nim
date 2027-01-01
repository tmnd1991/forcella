## BuildPages: snapshots in, HTML out. No effects besides what nimaki needs to draw.

import std/[sequtils, strutils, strformat, times]
import nimaki
import domain, model, prompt, graph, theme, editor

type
  Page* = object
    path*, html*: string

func link(url, text: string): string =
  if url.len > 0: fmt"""<a href="{esc url}">{esc text}</a>""" else: esc(text)

proc human(iso, pattern, shown: string): string =
  ## An unreadable date is shown as it is.
  try: iso.parse(pattern, utc()).format(shown) except TimeParseError: iso

func day(c: Classified): string = c.commit.date[0 ..< min(10, c.commit.date.len)]

func anchor(d: Direction): string = replace($d, ' ', '-')

func plural(n: int, noun: string): string = $n & " " & noun & (if n == 1: "" else: "s")

proc lastRunLine(lastRun: string): string =
  let shown = human(lastRun, "yyyy-MM-dd'T'HH:mm:ss'Z'", "d MMMM yyyy, HH:mm 'UTC'")
  fmt"""<p class="muted">Last run <time data-last datetime="{esc lastRun}">{esc shown}</time></p>"""

func route(w: Watch): string =
  func side(name, repo, branch: string, dir = ""): string =
    fmt"<dt>{name}</dt><dd>{link(webUrl(repo), repo)} <code>{esc branch}</code>" &
      (if dir.len > 0: fmt", directory <code>{esc dir}/</code>" else: "") & "</dd>"
  "<dl class=\"route\">" & side("Fork", w.fork, w.forkBranch) &
    side("Upstream", w.upstream, w.upstreamBranch, w.upstreamPath) & "</dl>"

proc counts(s: Snapshot, page = ""): string =
  ## The two numbers that matter, each a link to its section.
  result = "<div class=\"counts\">"
  for d in Direction:
    let dates = s.diffs[d].missing.map(day)
    let href = page & "#" & anchor(d)
    result.add(
      if dates.len == 0:
        fmt"""<a class="count calm" href="{href}"><b>In sync</b><span>nothing {d}</span></a>"""
      else:
        fmt"""<a class="count" href="{href}"><b>{dates.len}</b><span>{d}</span>""" &
          fmt"""<small>oldest from {esc human(min(dates), "yyyy-MM-dd", "d MMMM yyyy")}</small></a>""")
  result.add "</div>"

proc indexPage(snapshots: openArray[Snapshot], lastRun: string, source: Source): Page =
  let path = pagePath(IndexPage)
  var body = lastRunLine(lastRun) & "\n<ul class=\"watches\">\n"
  for s in snapshots:
    let page = pagePath(RepoPage, s.watch.id)
    body.add fmt"""<li class="watch"><div><h2><a href="{page}">{esc s.watch.id}</a></h2>{route(s.watch)}</div>"""
    body.add(
      if s.state == Failed:
        fmt"""<div class="counts"><div class="failed"><strong>Failed</strong><p>{esc s.error}</p><a href="{page}">See the full error</a></div></div>"""
      else: counts(s, page))
    body.add "</li>\n"
  Page(path: path, html: layout(Pages[IndexPage].title, path, body & "</ul>\n" & editor(source, ""), fmt"<h1>{Tagline}</h1>"))

func commitTable(w: Watch, d: Direction, commits: seq[Classified]): string =
  result = """<table class="log"><thead><tr><th scope="col">Change</th><th scope="col">Commit</th><th scope="col">Author</th><th scope="col">Date</th></tr></thead><tbody>
"""
  for c in commits:
    let chip = if c.status == Missing: "" else: fmt"""<span class="chip">{toLowerAscii($c.status)}</span>"""
    let reason = if c.reason.len > 0: fmt"""<span class="reason">{esc c.reason}</span>""" else: ""
    var data, choice = ""
    if c.status == Missing: # `edit.nim` fills the choice
      data = " data-sha=\"" & esc(c.commit.sha) & "\" data-subject=\"" & esc(c.commit.subject) & "\""
      choice = "<div class=\"choice\"></div>"
    result.add fmt"""<tr{data}><td class="subject">{chip}{esc c.commit.subject}{reason}{choice}</td>""" &
      fmt"""<td><code>{link(commitUrl(w.source(d), c.commit.sha), c.commit.sha.short)}</code></td>""" &
      fmt"<td>{esc c.commit.author}</td><td>{esc c.day}</td></tr>" & "\n"
  result.add "</tbody></table>\n"

func diffSection(s: Snapshot, d: Direction): string =
  let diff = s.diffs[d]
  let missing = diff.missing
  result = fmt"""<section class="diff" id="{anchor(d)}"><h2>{(if missing.len > 0: $missing.len else: "Nothing")} {d}</h2>
<p class="muted">{plural(diff.total, "commit")} on {esc s.watch.source(d)} since <code>{esc diff.baseline.short}</code>"""
  if diff.outside > 0: result.add fmt", {diff.outside} of them already reachable"
  result.add ".</p>\n"
  if missing.len > 0:
    result.add fmt"""<div class="act"><button data-copy="prompt-{ord d}">{esc Prompts[d].button}</button><button class="quiet" type="button" data-edit aria-pressed="false" hidden>Edit overrides</button>
<details><summary>Show prompt</summary><textarea id="prompt-{ord d}" aria-label="{esc Prompts[d].title}" readonly>{esc buildPrompt(s, d)}</textarea></details></div>
""" & commitTable(s.watch, d, missing)
  var handled: seq[Classified]
  var parts: seq[string]
  for status in [Equivalent, Excluded, Merge]:
    let some = diff.commits.filterIt(it.status == status)
    handled.add some
    if some.len > 0: parts.add $some.len & " " & toLowerAscii($status)
  if handled.len > 0:
    result.add fmt"""<details class="handled"><summary>{plural(handled.len, "commit")} with nothing to do: {parts.join(", ")}</summary>
""" & commitTable(s.watch, d, handled) & "</details>\n"
  result.add "</section>\n"

proc repoPage(s: Snapshot, lastRun: string, source: Source): Page =
  let path = pagePath(RepoPage, s.watch.id)
  var body = fmt"""<div class="top"><div><h1>{esc s.watch.id}</h1>{route(s.watch)}{lastRunLine(lastRun)}</div>"""
  if s.state == Failed:
    body.add """<div class="failed"><strong>Failed</strong>This repository could not be compared.</div></div>
<pre class="error">""" & esc(s.error) & "</pre>"
  else:
    body.add counts(s) & "</div>\n"
    for warning in s.warnings: body.add fmt"""<p class="bad">{esc warning}</p>""" & "\n"
    for d in Direction: body.add diffSection(s, d)
  body.add editor(source, "../", s.watch.id)
  Page(path: path, html: layout(s.watch.id, path, body))

proc modelPage(): Page =
  let path = pagePath(ModelPage)
  var body = "<h1>Model</h1>\n<p>The program is data. These diagrams and tables are generated from the same constants it runs.</p>\n"
  for v in diagrams():
    func row(cells: seq[string], tag: string): string =
      "<tr>" & cells.mapIt(fmt"<{tag}>{esc it}</" & tag[0 .. 1] & ">").join & "</tr>"
    body.add panel(fmt"<h2>{esc v.title}</h2><p>{esc v.note}</p><table><thead>" & row(v.head, "th scope=\"col\"") &
      "</thead><tbody>" & v.rows.mapIt(row(it, "td")).join & "</tbody></table>" &
      fmt"""<details><summary>Mermaid source</summary><pre class="source">{esc v.mermaid}</pre></details>""",
      render(v.mermaid).svg)
  Page(path: path, html: layout(Pages[ModelPage].title, path, body))

proc buildPages*(snapshots: openArray[Snapshot], lastRun: string, source: Source): seq[Page] =
  for kind in PageKind:
    case kind
    of IndexPage: result.add indexPage(snapshots, lastRun, source)
    of RepoPage:
      for s in snapshots: result.add repoPage(s, lastRun, source)
    of ModelPage: result.add modelPage()
