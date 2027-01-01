# Decisions

The design is in [phylosophy.md](phylosophy.md). Here is what was settled or added while building.

1. **Snapshots live on the `data` branch**; `main` holds only code and configuration.
2. **The list of forks is explicit**; several branches of a repository are separate watches.
3. **The dashboard is public**, in English.
4. **`upstreamPath`** (not in the design): a fork split from an upstream directory, like
   `bifrost-cli` from `maximhq/bifrost/cli`, shares no SHA with it. Upstream commits are
   limited to that directory and their patch-ids computed on paths relative to it.
   Both baselines are then mandatory.
5. **The run date is an input** (`--now`), kept in `data/run.json`, apart from the
   per-repository snapshots. So equal inputs give equal bytes, and each day's commit on
   `data` shows that the schedule is alive.
6. **`Outside` commits are only counted**, not listed, to keep snapshots small.
7. **Copies are searched from where the work forked off**, not from the current common
   ancestor: after the fork merges upstream, an upstream copy of a fork commit is older than
   the ancestor and would otherwise stay "missing" for good.
8. **HTML is written by hand-rolled `func`s**, escaping everything; nimaki draws the diagrams
   at build time (no JavaScript library), nimib writes the guide, yammy reads the YAML.
9. **The dashboard and the guide share one frame** (`theme.nim`, with `theme.css` and
   `ridge.svg` embedded at compile time) and load nothing external. Raw logo orange and pink
   are for drawings only: text uses darker variants, to stay readable.
10. **The dashboard edits overrides by making a patch**, never by writing. `patch.nim` finds
    where to insert lines with yammy's own parser, then parses its result: if that breaks the
    invariants on patches (a `[...]` list, for instance), it refuses. Commits are written with
    their full SHA. What the page does is in the model (`ChoiceFlow`, `TrayFlow`);
    `edit.nim` interprets it.
11. **`edit.nim` is compiled to JavaScript while the program compiles** and published once as
    `edit.js`, about 70 kB compressed: most of it is the YAML parser.
12. **One promise the compiler cannot check**: `config.parsed` declares yammy's parser free of
    side effects, because its recursion hides it. It wraps the parser alone, so that
    `parseConfig`, `validate` and `buildPatch` can be `func`s.

## To verify

- Whether the bot's commit on `data` counts as activity against GitHub disabling scheduled
  workflows after 60 days. The dashboard flags a last run older than two days.
