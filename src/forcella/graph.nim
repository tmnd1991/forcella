## The `graph` view: Mermaid derived from the model. Nothing here is drawn by hand.

import std/[sequtils, strutils]
import domain, model

func scope(s: Step): string =
  $s.effect & (if s.perRepo: ", per repo" else: "")

func pipelineGraph*(): string =
  result = "flowchart TD\n"
  let steps = order(Steps, Sources)
  for s in steps:
    result.add "  " & $s.kind & "[\"" & $s.kind & "<br/>" & s.scope & "\"]\n"
  for s in steps:
    for a in s.needs:
      for producer in steps:
        if producer.gives == a:
          result.add "  " & $producer.kind & " -->|" & $a & "| " & $s.kind & "\n"

func lifecycleGraph*(): string =
  result = "stateDiagram-v2\n  [*] --> " & $Pending & "\n"
  for t in Lifecycle:
    result.add "  " & $t.src & " --> " & $t.dst & ": " & t.label & "\n"
  result.add "  " & $Published & " --> [*]\n"

func flowGraph*[S, E](flow: openArray[Edge[S, E]], ends: set[S]): string =
  result = "stateDiagram-v2\n  [*] --> " & $S.low & "\n"
  for e in flow:
    result.add "  " & $e.src & " --> " & $e.dst & ": " & $e.on & "\n"
  for s in ends: result.add "  " & $s & " --> [*]\n"

func decisionGraph*(): string =
  result = "flowchart TD\n  S([\"commit of the source after the baseline\"]) --> Q0\n"
  for i, rule in Rules:
    let next = if i == Rules.high: $Otherwise else: "Q" & $(i + 1)
    result.add "  Q" & $i & "{\"" & $rule.fact & "\"}\n"
    result.add "  Q" & $i & " -->|yes| " & $rule.status & "\n"
    result.add "  Q" & $i & " -->|no| " & next & "\n"

func promptGraph*(): string =
  result = "flowchart LR\n  S[\"diff snapshot\"] --> D{\"direction\"}\n"
  for d in Direction:
    result.add "  D -->|" & $d & "| P" & $ord(d) & "[\"" & Prompts[d].title & "<br/>" &
      Prompts[d].sections.mapIt($it.kind).join("<br/>") & "\"]\n"

type View* = object ## a diagram and the same facts as a table
  title*, note*, mermaid*: string
  head*: seq[string]
  rows*: seq[seq[string]]

func diagrams*(): seq[View] =
  @[View(title: "Pipeline", mermaid: pipelineGraph(),
         note: "Each step says what it needs and what it gives. Their order follows from that.",
         head: @["Step", "Needs", "Gives", "Effect"],
         rows: order(Steps, Sources).mapIt(@[$it.kind, toSeq(it.needs).join(", "), $it.gives, it.scope])),
    View(title: "Repository lifecycle", mermaid: lifecycleGraph(),
         note: "A repository that fails still gets its page, with the reason.",
         head: @["From", "To", "When"], rows: Lifecycle.mapIt(@[$it.src, $it.dst, it.label])),
    View(title: "Commit classification", mermaid: decisionGraph(),
         note: "Each commit is asked these questions in order. The first yes decides.",
         head: @["Question", "Status"],
         rows: Rules.mapIt(@[$it.fact, $it.status]) & @[@["otherwise", $Otherwise]]),
    View(title: "Choosing an override", mermaid: flowGraph(ChoiceFlow, ChoiceEnds),
         note: "What each missing commit goes through on the page of its watch.",
         head: @["From", "To", "When"], rows: ChoiceFlow.mapIt(@[$it.src, $it.dst, $it.on])),
    View(title: "Saving the choices", mermaid: flowGraph(TrayFlow, TrayEnds),
         note: "The pending choices of every watch. A change discards the patch made before it.",
         head: @["From", "To", "When"], rows: TrayFlow.mapIt(@[$it.src, $it.dst, $it.on])),
    View(title: "Prompts", mermaid: promptGraph(),
         note: "One template per direction, filled with the commits of the snapshot.",
         head: @["Direction", "Prompt"], rows: Direction.mapIt(@[$it, Prompts[it].title]))]
