<div align="center">
<img src="docs/logo.svg" width="128" alt="">
<h1>Forcella</h1>
<p>What your forks miss, and what you have not contributed back.</p>
<p><a href="https://tmnd1991.github.io/forcella/">Dashboard</a> · <a href="https://tmnd1991.github.io/forcella/guide/">Guide</a> · <a href="https://tmnd1991.github.io/forcella/model.html">Model</a></p>
</div>

A *forcella* is a narrow pass in the Dolomites. The word also means a fork.

GitHub Actions runs it daily (or on demand). For each watched fork it compares both
directions with `git`, saves a JSON snapshot on the `data` branch and publishes a dashboard
on GitHub Pages, with a ready-made prompt for an AI agent to do the alignment or prepare the
contribution. It observes only: it never pushes to a watched repository.

## Watch a fork

Edit [`forcella.yaml`](forcella.yaml). Unknown keys are errors.

| Key | Meaning |
| --- | --- |
| `id` | name of the watch and of its page |
| `fork`, `upstream` | `owner/name`, an https URL or an absolute path |
| `forkBranch`, `upstreamBranch` | default `main` |
| `upstreamPath` | the fork is a split of this upstream directory |
| `baseline.forkSideFrom`, `.upstreamSideFrom` | where to start; default is the common ancestor |
| `overrides` | `{commit, action: ignore \| ported, reason}`, for what patch-id cannot see (squashes) |

Overrides can also be added from the dashboard: on the page of a watch, **Edit overrides**
gives each missing commit the actions *Ignore* and *Ported*. The choices stay in your browser,
across watches, until **Save** turns them into a patch of `forcella.yaml`, to download or to
paste as a `git apply` command at the root of your clone. Push it to `main` and the dashboard
refreshes.

## Run it

Needs Nim ≥ 2.2.4 and git ≥ 2.42.

```sh
nimble install -y --depsOnly
nimble build
./forcella run      # writes data/ and site/
./forcella plan     # what run would do
./forcella check    # validates model and configuration
./forcella graph    # Mermaid diagrams of the model
./forcella docs     # regenerates docs/MODEL.md
./forcella trace    # what happened in the last run
nimble test
nimble buildguide           # the executable guide, in site/guide/
```

## Set up on GitHub

1. Push to `main`.
2. Settings → Pages → Source: **GitHub Actions**.
3. Actions → *monitor* → *Run workflow*. The `data` branch is created on the first run.

Public repositories only, unless you give the workflow a git credential helper (URLs with
credentials are rejected). The dashboard is
public: it shows which forks you follow and what you have not contributed, and its pages
carry the text of `forcella.yaml`, comments included.

## Design

The program is a model made of plain data ([docs/MODEL.md](docs/MODEL.md)), read by several
interpreters. See [phylosophy.md](phylosophy.md) (in Italian) and [DECISIONS.md](DECISIONS.md).
