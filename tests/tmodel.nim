import std/[os, sequtils, strutils, unittest]
import forcella/[domain, model, graph, views]

suite "the model":
  test "the pipeline order is derived from what each step needs":
    check order(Steps, Sources).mapIt(it.kind) == @[
      LoadConfig, Validate, Fetch, ResolveBaseline, ListCommits, Classify,
      Snapshot, BuildPages, WriteSite]

  test "a step whose input nobody produces is reported":
    let withoutFetch = Steps.filterIt(it.kind != Fetch)
    check "the pipeline has a cycle or a missing input" in graphProblems(withoutFetch, Sources)

  test "a failed repository can still be published, never compared":
    check allowed(Failed, Published)
    check not allowed(Failed, Compared)

  test "a broken edit flow is reported":
    check flowProblems(ChoiceFlow, ChoiceEnds) == newSeq[string]()
    let noUndo = TrayFlow.filterIt(it.src != Refused)
    check "Refused is a dead end" in flowProblems(noUndo, TrayEnds)
    let twice = @TrayFlow & Edge[TrayState, TrayEvent](src: Ready, on: loseChoices, dst: Collected)
    check "Ready has two outcomes for: no choice left" in flowProblems(twice, TrayEnds)

  test "a choice needs a reason, and a patch never outlives its choices":
    for s in ChoiceState:
      if ChoiceFlow.next(s, giveReason) == Chosen and s != Chosen: check s == Asked
    check TrayFlow.next(Ready, changeChoices) == Collected

  test "every rule is drawn in the decision diagram":
    for rule in Rules:
      check $rule.fact in decisionGraph()

  test "the committed model reference is up to date":
    checkpoint "regenerate it with: ./forcella docs"
    check readFile(currentSourcePath().parentDir.parentDir / "docs" / "MODEL.md") == docsText()
