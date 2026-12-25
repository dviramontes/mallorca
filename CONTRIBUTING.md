# Contributing

Mallorca is pre-release software. Bug reports, fixes, documentation
improvements, and focused new features are welcome.

## Reporting bugs

Search the [issue tracker](https://github.com/dviramontes/mallorca/issues)
before opening a new report. Include:

- The Mallorca commit or release you tested.
- Your macOS and Odin versions.
- Clear steps to reproduce the problem.
- What you expected and what happened instead.
- A minimal `.orca` patch, when relevant.
- Relevant logs. Run Mallorca with `--debug` to include MIDI output details.

Please remove private information, credentials, and unrelated project data from
reports and attachments.

## Proposing changes

Open an issue before starting a large feature or a change to VM behavior. Small
bug fixes and documentation corrections can go directly to a pull request.

Follow Orca-c for VM behavior. Document any intentional differences in
both the pull request and [CHANGELOG.md](CHANGELOG.md).

Keep the architecture split intact:

- `src/core/` contains the headless VM and has no rendering, timing, MIDI, or
  filesystem access.
- The host owns rendering, timing, MIDI, networking, and file I/O.

## Development setup

Install the [build requirements](README.md#requirements), then run
`just setup` to fetch karl2d and fofoca. Use the Justfile recipes to
include the required `KARL2D_AUDIO_BACKEND=nil` definition.

## App icon

Run `just icon` after editing `assets/icon/render_icon.swift`. At 1024 px,
the Dock icon body spans 824 px. Smaller icons use size-specific margins.
Keep the corner radius at 30.13% of the body width and the superellipse
exponent at 2.85. Only sizes of 256 px and above include a shadow.

## Pull requests

Explain the user-visible result. Include steps or a patch that reviewers
can use to verify it.

- Update tests and documentation for behavior changes.
- Record notable user-facing changes in the changelog.

Run these checks before submitting.

```sh
just fmt
just check
just test
```
