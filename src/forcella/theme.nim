## The look shared by the dashboard and the guide: escaping, style, header, page frame.

import std/[strutils, strformat, uri]
import model

const
  Tagline* = "What your forks miss, and what you have not contributed back."
  GuidePath* = "guide/index.html"
  StaleAfterDays = 2

  Style = staticRead("theme.css")
  Ridge = staticRead("ridge.svg")
  # decorative: the name is written next to it
  Logo = staticRead("../../docs/logo.svg").replace("role=\"img\" aria-label=\"Forcella\"", "aria-hidden=\"true\"")
  Favicon = "data:image/svg+xml," & encodeUrl(staticRead("../../docs/favicon.svg"), usePlus = false)
  Csp = "default-src 'none'; style-src 'unsafe-inline'; script-src 'self' 'unsafe-inline'; img-src data:"

  Script = """
for (const b of document.querySelectorAll('button[data-copy]')) {
  const label = b.textContent, t = document.getElementById(b.dataset.copy);
  b.onclick = async () => {
    try { await navigator.clipboard.writeText(t.value) }
    catch { t.closest('details').open = true; t.select(); return }
    b.textContent = 'Copied'; setTimeout(() => b.textContent = label, 1500) } }
const last = document.querySelector('time[data-last]');
if (last && Date.now() - Date.parse(last.dateTime) > STALE * 864e5) {
  last.parentElement.classList.add('bad'); last.after('. Stale data: the scheduled run may be disabled.') }""".replace("STALE", $StaleAfterDays)

func esc*(s: string): string =
  s.multiReplace(("&", "&amp;"), ("<", "&lt;"), (">", "&gt;"), ("\"", "&quot;"), ("'", "&#39;"))

func layout*(title, path, body: string, lead = ""): string =
  ## `lead` replaces the small tagline of the header. `path` is where the page lives in the site.
  let root = "../".repeat(path.count('/'))
  let home = pagePath(IndexPage)
  var nav = ""
  for (href, text) in {home: "Forks", pagePath(ModelPage): "Model", GuidePath: "Guide"}:
    let current =
      if href == path: " aria-current=\"page\""
      elif href == home and path.startsWith("repo/"): " aria-current=\"true\""
      else: ""
    nav.add fmt"""<a href="{root}{href}"{current}>{text}</a>"""
  let intro = if lead.len > 0: lead else: fmt"""<p class="tagline">{Tagline}</p>"""
  fmt"""<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="{Csp}">
<title>{esc title} · Forcella</title><link rel="icon" href="{Favicon}"><style>{Style}</style></head>
<body><header{(if lead.len > 0: " class=\"tall\"" else: "")}>{Ridge}
<div class="wrap"><div class="bar"><a class="brand" href="{root}{home}">{Logo}Forcella</a><nav aria-label="Site">{nav}</nav></div>
{intro}</div></header>
<main class="wrap">
{body}
</main>
<footer class="wrap">Forcella only observes: it never pushes to a watched repository.</footer>
<script>{Script}</script></body></html>
"""

func panel*(text, svg: string): string =
  ## An explanation that stays in view beside a diagram that may be much taller.
  "<section class=\"split\"><div class=\"aside\">" & text & "</div>\n<div class=\"figure\">" & svg & "</div></section>\n"
