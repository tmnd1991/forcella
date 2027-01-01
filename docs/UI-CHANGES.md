# Interface changes

**Every pull request that changes the interface shows the change visually, on the pull
request itself.** The interface is whatever a person sees on the site: markup, style, text,
diagrams, behaviour in the browser.

- Show before and after. If the thing is new, after is enough.
- Show each state the change adds or alters, and a phone-size screen if the layout changes.
- Use a picture for a look, a short recording (GIF) for a behaviour that a picture cannot tell.
- Take them from the real site, built by `./forcella run`, not from a mock-up.
- If a later commit changes the look again, replace them.

The pictures must be visible in the description or in a comment, without signing in
anywhere else. Dropping the files in GitHub's editor is enough. From the command line, which
cannot upload there: commit them on the branch, remove them in the next commit, and link them
by the SHA of the first, so they never reach the files of `main`:

```md
![Edit mode](https://raw.githubusercontent.com/tmnd1991/forcella/<sha>/<path>.png)
```
