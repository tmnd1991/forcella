## The `graph` view: Mermaid derived from the model. Nothing here is drawn by hand.

import std/[sequtils, strutils]
import domain, model

func pipelineGraph*(): string =
  result = "flowchart TD\n"
  let steps = order(Steps, Sources)
  for s in steps:
    result.add "  " & $s.kind & "[\"" & $s.kind & "<br/>" & $s.effect &
      (if s.perRepo: ", per repo" else: "") & "\"]\n"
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

func diagrams*(): seq[tuple[title, mermaid: string]] =
  @[("Pipeline", pipelineGraph()), ("Repository lifecycle", lifecycleGraph()),
    ("Commit classification", decisionGraph()), ("Prompts", promptGraph())]
