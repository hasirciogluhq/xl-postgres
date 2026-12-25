# Contributing

## Before opening a pull request

- `test/run.sh` passes (README, "Development"). It starts a throwaway PostgreSQL server with `test/server.sh`; CI runs it against every
  version the README lists.
- A new behavior has a test: in `test/unit.test.xl` when it needs no server, else in `test/postgres.test.xl`.
- The README tables match the code.
- Commits are short [Conventional Commits](https://www.conventionalcommits.org/) (`feat: ...`, `fix: ...`). release-please picks the
  version from them; `version.xl`, `CHANGELOG.md` and `.release-please-manifest.json` are not edited by hand.

## License

Your contributions are licensed under the [Apache License 2.0](LICENSE).
