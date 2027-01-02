# Security policy

For anyone who has found a vulnerability in Notched, and anyone judging which inputs it treats as hostile. It says how to report one privately and what the scope is.

## Reporting a vulnerability

Report privately through GitHub's private vulnerability reporting on this repository: open the **Security** tab and choose **Report a vulnerability**. Don't open a public issue for a suspected vulnerability. Notched is a single-maintainer project, so acknowledgement and fixes are best effort.

## Scope

Notched runs locally, makes no network requests, and needs no permissions: it reads display facts and never captures the screen. The inputs to treat as hostile are the files and arguments it is given:

- **Profile files.** A profile is checked against the schema and its semantic rules before any geometry runs. A contour with a vertex outside the panel, a gap over 0.25 px, the wrong winding, or a self-crossing edge is refused, and the digest must match the canonical form.
- **Evidence and logs.** `notched reduce` reads observer trial logs, session files, and 16-bit TIFF, PNG, or PFM images. JPEG and HEIC are refused.
- **Submitted profiles and records.** A profile or reported record sent in an issue or a pull request comes from outside the project, and its text is input, never code. `notched validate` and `notched receive` refuse one that fails its schema or a semantic rule before anything else reads it, and the schema holds every string to a fixed pattern or list of values, an observer's `configuration` included. A reviewer runs `notched validate` on a submitted file before any build that includes it ([`docs/reviewing-profiles.md`](docs/reviewing-profiles.md)). `scripts/embed-profiles.sh` compiles the published profiles, the model catalogue and `preferred.json` into the library as base64 only, whose alphabet cannot end or leave a Swift string literal, and stops, naming the file, when a file name is outside `A-Za-z0-9,._-` or a line of its output is outside the base64 alphabet; the library gives each file back byte for byte.
- **MCP tool arguments.** `notched-mcp` takes the same arguments as the command line, over standard input and output. `--root DIR` limits the files a call may name.

Notched Measure and Notched write files only under `~/Library/Application Support/Notched Measure` and `~/Library/Application Support/Notched`, or under the folder `--seeds DIR` names for Notched. Both keep the contributor's handle in the app's own preferences. Each asks for a handle, not a real name, but cannot enforce that, so a contributor chooses one that is not a real name.

## Supported versions

Only the latest release receives fixes.
