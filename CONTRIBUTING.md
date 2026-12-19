# AI-assisted development workflow

Claude Code and other coding agents are treated as pair programmers, not autopilots. Every change
is reviewed and verified by a developer before merge.

## Workflow

1. Describe the change and constraints before editing.
2. Read the relevant code and existing patterns first.
3. Make small, focused changes with tests.
4. Run local verification:
   - `mix format --check-formatted`
   - `mix compile --warnings-as-errors`
   - `mix test`
5. For UI changes, verify in a browser with the strict CSP enabled and check for console errors.
6. Review generated code for security, authorization, migrations, and error handling.
7. Commit with a clear message and open a pull request when applicable.

## Review checklist

- No secrets or credentials committed.
- Authorization checks exist on every mutating action.
- Inputs are validated and outputs are escaped/sanitized.
- Database changes include migrations and indexes where needed.
- New dependencies are justified and pass `mix hex.audit`.
- Tests cover both success and failure paths.
- External integrations fail safely when credentials are missing.

## Tooling

- `AGENTS.md` describes project conventions for coding agents.
- `mix precommit` runs compile warnings, unused deps, formatter, and tests.
- CI runs tests, production compile, asset build, Docker image build, and Trivy scanning.
- Agents should not ship code they cannot explain or verify.
