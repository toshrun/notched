<p align="center">
  <img src="docs/brand/banner.webp" width="830" alt="Notched: a tape measure bent round a MacBook's notch, and two eyes checking it">
</p>

# Notched

The real outline of a MacBook's notch, in pixels, as a Swift library, a command line, an MCP server, and open data.

macOS reports the notch as a rectangle. The notch has rounded corners, so a mask, a glow, or a panel drawn to that rectangle shows a gap or an overlap. Notched gives the outline itself, and says how far to trust it.

<p align="center">
  <img src="docs/images/outline-and-rectangle.webp" width="760" alt="The notch of a 14-inch MacBook Pro (M5): the outline from Notched is dark, and the rectangle macOS reports sticks out past its rounded bottom corners in orange">
</p>

<p align="center"><sub>Drawn from the outline published for the 14-inch MacBook Pro (M5), a seed fitted by eye.</sub></p>

## Use it in a Swift app

```swift
// Package.swift
.package(url: "https://github.com/toshrun/notched", from: "0.5.0")
// target dependency
.product(name: "Notched", package: "notched")
```

```swift
import AppKit
import Notched

@MainActor func maskNotch(_ view: NSView) {
  let shape = ScreenShape(for: view.window?.screen ?? NSScreen.main!)  // points, never nil
  view.layer?.mask = shape.cutoutLayer(outset: 6)
  print(shape.trust)  // systemReported, seed, or measured
}
```

On a screen without a notch the path is empty. `ScreenShape.changes` reports a new display, a new mode, and a newly saved outline. [Swift guide](docs/swift.md).

Requires macOS 13 and Swift 6.0 (Xcode 16 or its Command Line Tools). No Screen Recording permission, and no network requests.

## Check this Mac

```sh
git clone https://github.com/toshrun/notched && cd notched
swift build -c release
.build/release/notched doctor
```

`doctor` names this Mac, the outline it has, what that outline is good for, and the next step. It exits 4 when no profile matches, and 0 for a display with no cut-out. [Install](docs/install.md) puts `notched` on the `PATH`, or uses the release archive.

## How far to trust an outline

| `trust` | Where the outline comes from | Published for |
|---|---|---|
| `measured` | A measuring session on the panel, with a stated error | No Mac |
| `seed` | A starting point, such as a fit by eye against the real notch | MacBook Pro 14-inch (M5), 3024 × 1964 |
| `systemReported` | The rectangle macOS reports, with square corners | Every other Mac with a notch |

[Coverage by model](docs/coverage.md) lists every catalogued Mac. A Mac that is not covered can be given its own outline, which [can be contributed](docs/contributing-profiles.md).

<details>
<summary><b>Fit this Mac's own outline</b></summary>

<br>

To save this Mac's own outline as a seed, the Notched app alone is enough, with no command line. The app needs macOS 15 and Xcode itself: Measure's SwiftUI macros plugin is not in the Command Line Tools.

1. Build it, signed with a certificate made once ([Build Notched](docs/checking.md#build-notched)): `(cd apps/NotchedApp && NOTCHED_SIGN_IDENTITY="Notched Development" sh scripts/build-app.sh)`.
2. Open it: `open apps/NotchedApp/build/Notched.app`. The home screen names this Mac and the outline it has.
3. Press Fit outline (Return, or key 1) and fit the three steps against the notch, Notch, Screen corners and Save, each opened filled in: Return moves on, and Return on Save writes the file. The seed is saved to `~/Library/Application Support/Notched/seeds`, and a card says so.
4. Press Results (key 5) on the home screen: the saved seed is listed with what it is good for, with Reveal in Finder (Return, or F) and Start over (R).

Measure (key 4) is optional: a seed is enough for a first outline. `notched doctor` then names this Mac's profile, the seed included.

</details>

## For agents

`notched mcp` serves the same geometry to any MCP client over standard input and output. Every tool only reads.

```json
{
  "mcpServers": {
    "notched": {
      "command": "/path/to/notched/.build/release/notched",
      "args": ["mcp"]
    }
  }
}
```

[Tools and arguments](docs/mcp.md) · [Agent skill](skills/notched/SKILL.md) · [`llms.txt`](llms.txt)

## Docs

| Page | Covers |
|---|---|
| [Install](docs/install.md) | Source, release archive, `PATH`, removal |
| [Swift](docs/swift.md) | `ScreenShape`, screenshots, the other products |
| [Command line](docs/cli.md) | One recipe per command |
| [MCP server](docs/mcp.md) | Tools, and the entry for an MCP client |
| [Check a Mac](docs/check-a-mac.md) | This Mac's notch, its profile, and making one |
| [Contribute a profile](docs/contributing-profiles.md) | Measure a panel and send the result |
| [Definition](docs/definition.md) | Schema, status ladder, error terms |

[All documentation](docs/README.md) · [Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md)

## Licence

Code: Apache-2.0 ([`LICENSE`](LICENSE)). Profiles, records, the model catalogue, and test vectors: CC BY 4.0 ([`LICENSE-DATA`](LICENSE-DATA)). The catalogue quotes short passages of Apple Support pages for citation; quoted text stays Apple's.

Credit line to copy:

```
Display data from Notched (https://github.com/toshrun/notched), CC BY 4.0
```

An app that ships the profiles puts that line in its acknowledgements. Everything published before this change, 0.4.0 and earlier included, stays CC0-1.0.
