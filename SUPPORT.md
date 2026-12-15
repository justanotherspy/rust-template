# Getting help

## Questions

Ask in a GitHub issue with the [question form][question]. Before you do,
check [README.md](README.md), `rust-template --help` and the
[existing issues][issues]; someone may have asked already. For problems
setting up a machine to work on the code, read the troubleshooting section
of [docs/dev-station.md](docs/dev-station.md#troubleshooting) first.

## Bugs and feature requests

Use the [bug report][bug] or [feature request][feature] form. A bug report
is most useful with:

- your operating system (macOS, Linux, Windows or WSL) and architecture
  (x86_64 or arm64);
- how you installed the tool (Homebrew, a release archive, `cargo install`,
  or built from source) and the output of `rust-template --version`;
- the exact command you ran, what you expected, and what happened instead,
  with any error output;
- for a problem with the development environment (the setup scripts, `just`
  recipes or CI), the output of `just doctor` (on Windows,
  `powershell -ExecutionPolicy Bypass -File scripts\setup.ps1 -Doctor`).

## Security issues

Do not open an issue for a vulnerability. Report it privately as
[SECURITY.md](SECURITY.md) describes.

## Conduct

Everyone taking part agrees to the [Code of Conduct](CODE_OF_CONDUCT.md),
which also says how to report a problem.

[issues]: https://github.com/justanotherspy/rust-template/issues
[question]: https://github.com/justanotherspy/rust-template/issues/new?template=question.yml
[bug]: https://github.com/justanotherspy/rust-template/issues/new?template=bug_report.yml
[feature]: https://github.com/justanotherspy/rust-template/issues/new?template=feature_request.yml
