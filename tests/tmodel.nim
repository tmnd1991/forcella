import std/[os, sequtils, strutils, unittest]
import fork_ranger/[domain, model, graph, views]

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

  test "every rule is drawn in the decision diagram":
    for rule in Rules:
      check $rule.fact in decisionGraph()

  test "the committed model reference is up to date":
    checkpoint "regenerate it with: ./fork_ranger docs"
    check readFile(currentSourcePath().parentDir.parentDir / "docs" / "MODEL.md") == docsText()
