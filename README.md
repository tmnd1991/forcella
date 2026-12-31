# fork-ranger 🌲

*What your forks miss, and what you have not contributed back.*

GitHub Actions runs it daily (or on demand). For each watched fork it compares both
directions with `git`, saves a JSON snapshot on the `data` branch and publishes a dashboard
on GitHub Pages, with a ready-made prompt for an AI agent to do the alignment or prepare the
contribution. It observes only: it never pushes to a watched repository.

## Watch a fork

Edit [`fork-ranger.yaml`](fork-ranger.yaml). Unknown keys are errors.

| Key | Meaning |
| --- | --- |
| `id` | name of the watch and of its page |
| `fork`, `upstream` | `owner/name`, an https URL or an absolute path |
| `forkBranch`, `upstreamBranch` | default `main` |
| `upstreamPath` | the fork is a split of this upstream directory |
| `baseline.forkSideFrom`, `.upstreamSideFrom` | where to start; default is the common ancestor |
| `overrides` | `{commit, action: ignore \| ported, reason}`, for what patch-id cannot see (squashes) |

## Run it

Needs Nim ≥ 2.2.4 and git ≥ 2.42.

```sh
nimble install -y --depsOnly
nimble build
./fork_ranger run      # writes data/ and site/
./fork_ranger plan     # what run would do
./fork_ranger check    # validates model and configuration
./fork_ranger graph    # Mermaid diagrams of the model
./fork_ranger docs     # regenerates docs/MODEL.md
./fork_ranger trace    # what happened in the last run
nimble test
nimble buildguide           # the executable guide, in site/guide/
```

## Set up on GitHub

1. Push to `main`.
2. Settings → Pages → Source: **GitHub Actions**.
3. Actions → *monitor* → *Run workflow*. The `data` branch is created on the first run.

Public repositories only, unless you give the workflow a git credential helper (URLs with
credentials are rejected). The dashboard is
public: it shows which forks you follow and what you have not contributed.

## Design

The program is a model made of plain data ([docs/MODEL.md](docs/MODEL.md)), read by several
interpreters. See [phylosophy.md](phylosophy.md) (in Italian) and [DECISIONS.md](DECISIONS.md).
