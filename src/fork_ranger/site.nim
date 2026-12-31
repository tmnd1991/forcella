## BuildPages: snapshots in, HTML out. No effects besides what nimaki needs to draw.

import std/[strutils, strformat]
import nimaki
import domain, model, prompt, graph

type
  Page* = object
    path*, html*: string

const
  StaleAfterDays = 2

  Style = """
:root{color-scheme:light dark;--fg:#1d2327;--bg:#fbfbf9;--mute:#687076;--line:#dcdcd6;--card:#fff;--accent:#0f7f8e;--bad:#c2410c}
@media(prefers-color-scheme:dark){:root{--fg:#e6e6e1;--bg:#15181a;--mute:#9aa4a9;--line:#30363a;--card:#1c2023;--accent:#4cc3d4;--bad:#fb923c}}
body{font:15px/1.5 system-ui,sans-serif;color:var(--fg);background:var(--bg);max-width:70rem;margin:0 auto;padding:1.5rem}
a{color:var(--accent)}nav{display:flex;gap:1rem;margin-bottom:1rem}.mute{color:var(--mute)}.bad{color:var(--bad);font-weight:600}
table{border-collapse:collapse;width:100%;background:var(--card)}th,td{border:1px solid var(--line);padding:.35rem .6rem;text-align:left;vertical-align:top}
.scroll{overflow-x:auto}code{font-size:.9em}button{font:inherit;padding:.4rem .9rem;border:1px solid var(--accent);border-radius:6px;background:var(--accent);color:var(--bg);cursor:pointer}
textarea{width:100%;height:22rem;font:12px/1.4 ui-monospace,monospace;background:var(--card);color:var(--fg);border:1px solid var(--line)}
.last{font-size:1.2rem}svg{max-width:100%;height:auto}"""

  Script = """
for (const b of document.querySelectorAll('button[data-copy]')) b.onclick = async () => {
  const t = document.getElementById(b.dataset.copy);
  try { await navigator.clipboard.writeText(t.value) }
  catch { t.closest('details').open = true; t.select(); return }
  const label = b.textContent; b.textContent = 'Copied'; setTimeout(() => b.textContent = label, 1500) };
const last = document.querySelector('time[data-last]');
if (last && Date.now() - Date.parse(last.dateTime) > STALE * 864e5) {
  last.parentElement.classList.add('bad'); last.after(' — stale data: the scheduled run may be disabled') }"""

func esc*(s: string): string =
  s.multiReplace(("&", "&amp;"), ("<", "&lt;"), (">", "&gt;"), ("\"", "&quot;"), ("'", "&#39;"))

func link(url, text: string): string =
  if url.len > 0: fmt"""<a href="{esc url}">{esc text}</a>""" else: esc(text)

func layout(title, root, body: string): string =
  let script = Script.replace("STALE", $StaleAfterDays)
  fmt"""<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'">
<title>{esc title} · fork-ranger</title><style>{Style}</style></head>
<body><nav><a href="{root}{pagePath(IndexPage)}">Forks</a><a href="{root}{pagePath(ModelPage)}">Model</a><a href="{root}guide/index.html">Guide</a></nav>
<h1>{esc title}</h1>
{body}
<script>{script}</script></body></html>
"""

func lastRunLine(lastRun: string): string =
  fmt"""<p class="last">Last run: <time data-last datetime="{esc lastRun}">{esc lastRun}</time></p>"""

func stateCell(s: Snapshot): string =
  if s.state == Failed: """<span class="bad">Failed</span>""" else: $s.state

func indexPage(snapshots: openArray[Snapshot], lastRun: string): Page =
  var rows = ""
  for s in snapshots:
    let w = s.watch
    var counts = ""
    for d in Direction:
      counts.add "<td>" & (if s.state == Failed: "–" else: $s.diffs[d].count(Missing)) & "</td>"
    rows.add fmt"""<tr><td><a href="{pagePath(RepoPage, w.id)}">{esc w.id}</a></td>""" &
      fmt"""<td>{link(webUrl(w.fork), w.fork)}</td><td>{link(webUrl(w.upstream), w.upstream)}</td>""" &
      "<td>" & stateCell(s) & "</td>" & counts & "</tr>\n"
  var heads = ""
  for d in Direction: heads.add "<th>" & capitalizeAscii($d) & "</th>"
  let body = lastRunLine(lastRun) &
    fmt"""<div class="scroll"><table><tr><th>Watch</th><th>Fork</th><th>Upstream</th><th>State</th>{heads}</tr>
{rows}</table></div>"""
  Page(path: pagePath(IndexPage), html: layout(Pages[IndexPage].title, "", body))

func diffSection(s: Snapshot, d: Direction): string =
  let diff = s.diffs[d]
  let w = s.watch
  result = fmt"""<h2 id="{ord d}">{capitalizeAscii($d)}</h2>
<p class="mute">From baseline <code>{esc diff.baseline.short}</code>: {diff.total} commits. """
  var parts: seq[string]
  for status in CommitStatus:
    parts.add $diff.count(status) & " " & toLowerAscii($status)
  result.add parts.join(", ") & ".</p>\n"
  let text = buildPrompt(s, d)
  if text.len > 0:
    let id = "prompt-" & $ord(d)
    result.add fmt"""<p><button data-copy="{id}">{esc Prompts[d].button}</button></p>
<details><summary>Show prompt</summary><textarea id="{id}" readonly>{esc text}</textarea></details>
"""
  if diff.commits.len == 0:
    result.add "<p>Nothing to show.</p>\n"
    return
  var rows = ""
  for status in [Missing, Equivalent, Excluded, Merge]:
    for c in diff.commits:
      if c.status != status: continue
      rows.add "<tr><td>" & $status & (if c.reason.len > 0: "<br><span class=\"mute\">" & esc(c.reason) & "</span>" else: "") &
        "</td><td><code>" & link(commitUrl(w.source(d), c.commit.sha), c.commit.sha.short) &
        "</code></td><td>" & esc(c.commit.subject) & "</td><td>" & esc(c.commit.author) &
        "</td><td>" & esc(c.commit.date[0 ..< min(10, c.commit.date.len)]) & "</td></tr>\n"
  result.add fmt"""<div class="scroll"><table><tr><th>Status</th><th>Commit</th><th>Subject</th><th>Author</th><th>Date</th></tr>
{rows}</table></div>
"""

func repoPage(s: Snapshot, lastRun: string): Page =
  let w = s.watch
  var body = lastRunLine(lastRun) &
    fmt"""<p>{link(webUrl(w.fork), w.fork)} <code>{esc w.forkBranch}</code> ← {link(webUrl(w.upstream), w.upstream)} <code>{esc w.upstreamBranch}</code>"""
  if w.upstreamPath.len > 0: body.add " (directory <code>" & esc(w.upstreamPath) & "/</code>)"
  body.add "</p>\n"
  if s.state == Failed:
    body.add """<p class="bad">This repository could not be compared.</p><pre>""" & esc(s.error) & "</pre>"
  else:
    for warning in s.warnings: body.add """<p class="bad">""" & esc(warning) & "</p>\n"
    for d in Direction: body.add diffSection(s, d)
  Page(path: pagePath(RepoPage, w.id), html: layout(w.id, "../", body))

proc modelPage(): Page =
  var body = "<p>These diagrams are generated from the same constants the program runs.</p>\n"
  for (title, mermaid) in diagrams():
    body.add "<h2>" & esc(title) & "</h2>\n<div class=\"scroll\">" & render(mermaid).svg &
      "</div>\n<details><summary>Mermaid source</summary><pre>" & esc(mermaid) & "</pre></details>\n"
  Page(path: pagePath(ModelPage), html: layout(Pages[ModelPage].title, "", body))

proc buildPages*(snapshots: openArray[Snapshot], lastRun: string): seq[Page] =
  for kind in PageKind:
    case kind
    of IndexPage: result.add indexPage(snapshots, lastRun)
    of RepoPage:
      for s in snapshots: result.add repoPage(s, lastRun)
    of ModelPage: result.add modelPage()
