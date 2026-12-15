# mise-browser

A [mise environment plugin](https://mise.jdx.dev/env-plugin-development.html) that routes
`xdg-open` and `$BROWSER` to a browser you choose **per project directory** — a flatpak app
(e.g. Chrome with a specific profile) or a regular system executable.

Inside a project that enables it, anything that opens a URL or HTML file (CLI tools,
`python -m webbrowser`, `npm open`, scripts calling `xdg-open`, …) uses the configured
browser. Outside the project, nothing changes.

## Requirements

- A recent mise with environment-plugin support (`mise --version`; tested with 2026.12.6)
- Linux with `flatpak` (for `flatpak:` specs) and `xdg-utils` (`/usr/bin/xdg-open`)
- No `jq` needed — profile lookup uses mise's built-in Lua `json`/`file` modules

## Install

Link a local checkout (edits take effect immediately):

```sh
mise plugins link browser /path/to/mise-browser
```

Or install from GitHub:

```sh
mise plugins install browser https://github.com/Br0kenByDes1gn/mise-browser
```

Or declare it per project:

```toml
[plugins]
browser = "https://github.com/Br0kenByDes1gn/mise-browser"
```

## Usage

```toml
# .mise.toml
[env]
_.browser = { browser = "flatpak:com.google.Chrome", profile = "expert.micro1.ai" }
```

Shorthand (no profile):

```toml
[env]
_.browser = "flatpak:com.google.Chrome"
```

System browser — the spec is any executable path or command on PATH:

```toml
[env]
_.browser = { browser = "/usr/bin/chromium-browser" }
# or: _.browser = "firefox"
```

### Config via any mise env mechanism

The plugin reads the plain env vars `MISE_BROWSER` and `MISE_BROWSER_PROFILE`. Directive
options win, but any value already in the environment is picked up, so you can also configure
it through a `[env]` table, `_.file`, `_.source`, or exported shell vars:

```toml
[env]
MISE_BROWSER = "flatpak:com.google.Chrome"
MISE_BROWSER_PROFILE = "expert.micro1.ai"
_.browser = {}   # activates the shim; picks up the vars above
```

```sh
# config/project.env, loaded with _.file = "config/project.env"
MISE_BROWSER=flatpak:com.google.Chrome
MISE_BROWSER_PROFILE=expert.micro1.ai
```

Define the vars **before** the `_.browser` directive — hooks see the env built so far.

## Options / environment contract

| Directive option | Env var                 | Meaning                                                        |
| ---------------- | ----------------------- | -------------------------------------------------------------- |
| `browser`        | `MISE_BROWSER`          | `flatpak:<app-id>` or an executable path/command               |
| `profile`        | `MISE_BROWSER_PROFILE`  | Chrome profile display name (flatpak Chrome only, for now)     |

Exported by the plugin when a browser is configured:

| Var                          | Value                                             |
| ---------------------------- | ------------------------------------------------- |
| `BROWSER`                    | `mise-browser-wrapper`                            |
| `MISE_BROWSER_PROJECT_ROOT`  | project config root (used for file forwarding)    |
| `MISE_BROWSER_PROFILE_DIR`   | resolved Chrome profile directory (e.g. `Profile 1`) |

## How it works

- `hooks/mise_path.lua` prepends the plugin's `bin/` to `PATH`.
- `bin/xdg-open` shadows the system opener: URL-ish args (`http(s)://`, `file://`, `mailto:`,
  `*.html`) go to `bin/mise-browser-wrapper`; everything else falls through to
  `/usr/bin/xdg-open`. With no `MISE_BROWSER` set it is a pure pass-through.
- `bin/mise-browser-wrapper` dispatches on the spec:
  - `flatpak:<app-id>` — launches the flatpak detached with `--file-forwarding`. For a single
    local file under the project root it forwards the whole project directory so relative
    links (e.g. `../blobs`) resolve. With a profile, it passes `--profile-directory=`.
  - anything else — `exec`s the executable with the original arguments.
- `hooks/mise_env.lua` resolves the Chrome profile name to a profile directory from
  `$HOME/.var/app/<app>/config/google-chrome/Local State` at env-build time. Resolution
  failures are deferred to open time (a bad profile does not break `mise env`).

## Limitations / future work

- Profile support currently covers the Chrome flatpak (`com.google.Chrome`) only; the
  `Local State` path and `/app/bin/chrome` binary are Chrome-specific. Other Chromium
  flatpaks, Firefox, and system-browser profiles can be added in the hook + wrapper.
- Executable specs are a single command; arguments are not parsed from the spec.