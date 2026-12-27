# MCP server

For anyone connecting an MCP client to Notched's geometry. The server is `notched mcp`, or the separate program `notched-mcp`; both are the same server over standard input and output. [`agents.md`](agents.md#mcp-server) has the protocol details, argument types, and errors.

## Start and check

```sh
notched mcp [--profiles DIR]... [--root DIR]...
printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"tools/list"}' | notched mcp
```

The second line prints one JSON-RPC answer listing the tools, starting `{"id":1,"jsonrpc":"2.0","result":{"tools":[`. `--profiles` adds folders of profile files to the published ones. A tool's `profile` argument is a file path or a profile id; without one, the built-in display's most trusted profile is used. To try the tools on a Mac with no profile, pass `vectors/profile-synthetic-seed.json`.

`--root DIR`, repeatable, limits the files a call may name: a profile path, an `image`, or a `record` outside every root, after `..` and symbolic links are resolved, is a usage error. Ids and the `--profiles` folders are not limited. Without `--root`, any readable path is read. [`agents.md`](agents.md#mcp-server) has the rules.

## Tools

| Tool | Arguments |
|---|---|
| `list_displays` | none |
| `get_reported_geometry` | none |
| `doctor` | `record` (a record file; this Mac's built-in display when omitted, macOS only) |
| `models` | none |
| `get_profile` | `profile` |
| `get_coverage` | `profile`, `display_mode` (such as `3024x1964`; the panel's own size when omitted) |
| `export_path` | `profile`, `format` (`svg`, `svg-path`, or `points`), `offset` (px) |
| `transform` | `points`, `from`, `to`, and `display` or `geometry` |
| `validate_shape` | `profile`, and `svg_or_path` or `image` with `ink`; `tolerance` (px, 0.5) |

A shape outside the tolerance is a result, not an error: `within` is `false`. So is a `doctor` report with no matching profile: `ok` is `false`, `error` is `no-profile`, `profile` is `null` and `next` says what to do. `doctor` and `list_displays` add `cutout.statedKind` (`hole`, with `cutout.sources`) when a source states a hole where macOS reports a rectangle and no profile matches; `cutout.kind` is then `unknown`. `doctor` and `models` return the documents `notched doctor --json` and `notched models --json` print.

## Client entry

Replace the path with the absolute path on the machine:

```json
{
  "mcpServers": {
    "notched": {
      "command": "/path/to/notched/.build/release/notched-mcp",
      "args": ["--profiles", "/path/to/profiles"]
    }
  }
}
```

[`agents.md`](agents.md#client-configuration) has the same entry for clients configured from a terminal or a TOML file.
