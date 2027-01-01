# Interface changes

**Every pull request that changes the interface has an artifact that shows the change
visually.** It goes in the **Artifacts** tab of the pull request
([GitHub's guide](https://docs.github.com/en/pull-requests/how-tos/review-pull-requests/adding-artifacts-to-a-pull-request)),
never in the repository. The interface is whatever a person sees on the site: markup, style,
text, diagrams, behaviour in the browser.

- Show before and after. If the thing is new, after is enough.
- Show each state the change adds or alters, and a phone-size screen if the layout changes.
- Use a picture for a look, a short recording for a behaviour that a picture cannot tell.
- Take them from the real site, built by `./forcella run`, not from a mock-up.
- Name the artifact `ui-changes`. An artifact belongs to a commit: publish it again, under the
  same name, after every push, with new pictures if the look has changed.

## Publish it

With the GitHub CLI, from a Markdown report and its pictures:

```sh
gh extension install github/gh-pr-artifact
gh pr-artifact publish <pull request URL> --name ui-changes --body-file report.md \
  --attach before.png --attach after.png
```

With the REST API alone, from one HTML page that carries its pictures as `data:` URLs.
`artifact.json` is `{"type": "embedded_html", "body": "<the page>", "commit_oid": "<head SHA>"}`:

```sh
gh api -X PUT repos/tmnd1991/forcella/pulls/<number>/artifacts/ui-changes --input artifact.json
```

The feature is in public preview: to see the tab, turn on *Pull Request Artifacts* in your
profile menu, under *Feature preview*.
