<p align="center">
  <img src="docs/brand/notched.svg" width="112" alt="Notched icon: a tape measure bent round a notch, and two eyes checking it">
</p>

# Notched

The real outline of a MacBook's notch, in pixels, with a stated error. macOS reports only a rectangle. Notched publishes measured outlines as data, plus a Swift library, a command line, and an MCP server to use them.

> **Status: 0.4.** One outline is published: a hand fit (a *seed*) of the MacBook Pro 14-inch (M5) panel, 3024 × 1964. Other Macs fall back to the rectangle macOS reports, and every result says which of the two it is. [Coverage by model](docs/coverage.md).

## Quick start

```sh
git clone https://github.com/toshrun/notched && cd notched
swift build -c release
.build/release/notched doctor
```

`doctor` names this Mac, its profile, what that profile is good for, and the next step; it exits 4 when no profile matches, and 0 for a display with no cut-out. Requires macOS 13 and Swift 6.0 (Xcode 16 or its Command Line Tools). The Notched app (`apps/NotchedApp`) needs macOS 15 and Xcode itself: Measure's SwiftUI macros plugin is not in the Command Line Tools. [Install](docs/install.md) puts `notched` on the `PATH` or uses the release archive.

To save this Mac's own outline as a seed, the Notched app alone is enough, with no command line:

1. Build it, signed with a certificate made once ([Build Notched](docs/checking.md#build-notched)): `(cd apps/NotchedApp && NOTCHED_SIGN_IDENTITY="Notched Development" sh scripts/build-app.sh)`.
2. Open it: `open apps/NotchedApp/build/Notched.app`. The home screen names this Mac and the outline it has.
3. Press Fit outline (Return, or key 1) and fit the three steps against the notch, Notch, Screen corners and Save, each opened filled in: Return moves on, and Return on Save writes the file. The seed is saved to `~/Library/Application Support/Notched/seeds`, and a card says so.
4. Press Results (key 5) on the home screen: the saved seed is listed with what it is good for, with Reveal in Finder (Return, or F) and Start over (R).

Measure (key 4) is optional: a seed is enough for a first outline. `notched doctor` then names this Mac's profile, the seed included.

## In a Swift app

```swift
// Package.swift: ScreenShape ships in 0.5.0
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

On a screen without a notch the path is empty. `ScreenShape.changes` reports display and mode changes, and a newly saved seed that changes the answer. [Swift guide](docs/swift.md).

Notched needs no Screen Recording permission and makes no network requests.

## Docs

| Page | Covers |
|---|---|
| [Install](docs/install.md) | Source, release archive, `PATH`, removal |
| [Command line](docs/cli.md) | One recipe per command |
| [MCP server](docs/mcp.md) | Tools, and the entry for an MCP client |
| [Swift](docs/swift.md) | `ScreenShape`, screenshots, the other products |
| [Check a Mac](docs/check-a-mac.md) | This Mac's notch, its profile, and making one |
| [Contribute a profile](docs/contributing-profiles.md) | Measure a panel and send the result |
| [Definition](docs/definition.md) | Schema, status ladder, error terms |

[Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md)

## Licence

Code: Apache-2.0 ([`LICENSE`](LICENSE)). Profiles, records, the model catalogue, and test vectors: CC BY 4.0 ([`LICENSE-DATA`](LICENSE-DATA)). The catalogue quotes short passages of Apple Support pages for citation; quoted text stays Apple's.

Credit line to copy:

```
Display data from Notched (https://github.com/toshrun/notched), CC BY 4.0
```

An app that ships the profiles puts that line in its acknowledgements. Everything published before this change, 0.4.0 and earlier included, stays CC0-1.0.
