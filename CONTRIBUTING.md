# Contributing

## Branches

- Never push to `main`. Changes reach it through a pull request.
- Start from an up-to-date `main` and name the branch `<type>/<short-kebab-description>`, for example `fix/empty-license`.
- Keep a branch to one purpose. Update it by rebasing on `origin/main`, not by merging `main` into it.
- Never force-push `main`, and never move or delete a tag. On your own branch, use `git push --force-with-lease` after a rebase.

## Commits

Use [Conventional Commits](https://www.conventionalcommits.org/) with the 50/72 rule:

```
type(scope): imperative summary in lowercase

A body wrapped at 72 columns that says what changed and why, and
what was verified.
```

- Types: `feat`, `fix`, `docs`, `refactor`, `test`, `chore`, `build`, `ci`, `perf`, `style`. The scope is optional.
- Aim for a subject of 50 characters; 72 is the limit. No full stop at the end.
- Mark a breaking change with `!` and a `BREAKING CHANGE:` footer. Put issue links in a footer too.
- Do not add `Co-Authored-By` or trailers that name an AI.
- Make one logical change per commit, with its tests and README changes in the same commit.
- Never commit secrets, keys, a real `.env` or large binaries.

## Checks

Run these before every commit; CI runs the same ones. They need Docker, `make`, `jq` and `openssl`.

```bash
make lint
make test
make check-commits
```

- Every bug fix gets a test that fails without the fix. Every new feature gets tests.
- `make test` uses fakes: no network and no containers. If you change how modules are built or deployed, also run `make deploy` and say in the pull request which Ignition version you used.

## Pull requests

- Write the title like a commit subject.
- In the body, say what changed and why, how it was tested, and what was not verified.
- Watch CI until it finishes and fix what fails. Fix a flaky test instead of re-running it.

## Releases

Versions follow [Semantic Versioning](https://semver.org/). A release is a `chore(release): X.Y.Z` commit on `main`, tagged `vX.Y.Z`.
