## Agent skills

### Issue tracker

Local markdown files under `.scratch/`. See `docs/agents/issue-tracker.md`.

### Triage labels

Default five-role vocabulary (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`). See `docs/agents/triage-labels.md`.

### Domain docs

Single-context (`GLOSSARY.md` and `docs/adr/` at the repo root). See `docs/agents/domain.md`.

## Documentation

Write expressive code. Add comments or Javadoc only for information the code cannot express. Create Markdown files under any `docs/` directory only when the user explicitly requests them.

## Visual previews

Whenever you create or update a standalone HTML preview, prototype, or design guide for user review, serve its directory with a background Python HTTP daemon bound to `127.0.0.1` (`python3 -m http.server <free-port> --bind 127.0.0.1 --directory <dir>`, reusing an already running server for that directory), verify HTTP `200` on the target file, and include the `http://localhost:<port>/<file>.html` URL in your response for RDP browser validation.

## Development workflow

Always use test-driven development (`/tdd`) for code changes in this repository: confirm the public seams under test before writing tests, work in vertical red-green cycles one slice at a time, test observable behavior at seams without mocking internal collaborators, and follow `CODING_STANDARDS.md`.
