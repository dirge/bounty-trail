Run `git diff --staged` and suggest a conventional commit message in English based on the staged changes.

Rules:

- Follow Conventional Commits: `type(scope): description`
- Valid types: feat, fix, chore, docs, refactor, test, ci, style
- Scope is optional but recommended (e.g. the package or component name)
- Description in imperative mood, lowercase, no trailing period
- Max 100 characters for the header

Output only the commit message, nothing else.
