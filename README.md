# mise-browser

A [mise environment plugin](https://mise.jdx.dev/env-plugin-development.html) that routes
the system opener (`xdg-open` on Linux, `open` on macOS) and `$BROWSER` to a browser you
choose **per project directory** — a flatpak app (e.g. Chrome with a specific profile) or a
regular system executable.

Inside a project that enables it, anything that opens a URL or HTML file (CLI tools,
`python -m webbrowser`, `npm open`, scripts calling `xdg-open`/`open`, …) uses the configured
browser. Outside the project, nothing changes.

## Platform support

| Platform | Opener shim | `$BROWSER` | Profiles            | flatpak specs |
| -------- | ----------- | ---------- | ------------------- | ------------- |
| Linux    | `xdg-open`  | yes        | Chrome + Firefox (flatpak & system) | yes |
| macOS    | `open`      | yes        | Chrome + Firefox (system) | —       |
| Windows  | — (TODO)    | — (TODO)   | — (TODO)            | —             |

Requirements: a recent mise with environment-plugin support (`mise --version`; tested with
2026.12.6); `flatpak` and `xdg-utils` on Linux for flatpak specs. On Windows the plugin is
currently a no-op (see [Limitations / future work](#limitations--future-work)).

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
_.browser = { browser = "flatpak:com.google.Chrome", profile = "work" }
```

`profile` is the browser profile's **display name**. In Chrome it is the name shown in the
profile picker (avatar icon in the toolbar) or at `chrome://settings/manageProfile`, e.g.
`Work` or `Personal`; it is not the profile directory (`Default`, `Profile 3`) — the plugin
resolves the name to the directory from the browser's `Local State`. In Firefox it is the
profile name shown in `about:profiles` (case-sensitive), e.g. `default-release`. The profile
must already exist — create it in Chrome via the profile picker → **Add**, or in Firefox via
`about:profiles` → **Create a New Profile**.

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

macOS — point at the browser binary inside the app bundle:

```toml
[env]
_.browser = { browser = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", profile = "work" }
```

Firefox — flatpak or system, same `profile` option:

```toml
[env]
_.browser = { browser = "flatpak:org.mozilla.firefox", profile = "work" }
# or system: _.browser = { browser = "/usr/bin/firefox", profile = "work" }
# macOS:   _.browser = { browser = "/Applications/Firefox.app/Contents/MacOS/firefox", profile = "work" }
```

### Config via any mise env mechanism

The plugin reads the plain env vars `MISE_BROWSER` and `MISE_BROWSER_PROFILE`. Directive
options win, but any value already in the environment is picked up, so you can also configure
it through a `[env]` table, `_.file`, `_.source`, or exported shell vars:

```toml
[env]
MISE_BROWSER = "flatpak:com.google.Chrome"
MISE_BROWSER_PROFILE = "work"
_.browser = {}   # activates the shim; picks up the vars above
```

```sh
# config/project.env, loaded with _.file = "config/project.env"
MISE_BROWSER=flatpak:com.google.Chrome
MISE_BROWSER_PROFILE=work
```

Define the vars **before** the `_.browser` directive — hooks see the env built so far.

## Options / environment contract

| Directive option | Env var                 | Meaning                                                        |
| ---------------- | ----------------------- | -------------------------------------------------------------- |
| `browser`        | `MISE_BROWSER`          | `flatpak:<app-id>` or an executable path/command               |
| `profile`        | `MISE_BROWSER_PROFILE`  | Chrome/Firefox profile name (for now)                        |

Exported by the plugin when a browser is configured:

| Var                          | Value                                             |
| ---------------------------- | ------------------------------------------------- |
| `BROWSER`                    | `mise-browser-wrapper`                            |
| `MISE_BROWSER_ENGINE`        | `chrome` or `firefox`, when recognized            |
| `MISE_BROWSER_PROJECT_ROOT`  | project config root (used for file forwarding)    |
| `MISE_BROWSER_PROFILE_DIR`   | resolved Chrome profile directory (e.g. `Profile 1`) |

## How it works

- `hooks/mise_path.lua` prepends the plugin's `bin/` to `PATH` (plus `bin-darwin/` on macOS).
- `bin/xdg-open` (Linux) and `bin-darwin/open` (macOS) shadow the system opener: URL-ish args
  (`http(s)://`, `file://`, `mailto:`, `*.html`) go to `bin/mise-browser-wrapper`; everything
  else falls through to the real opener. The macOS shim also falls through when flags are
  present (e.g. `open -a Safari <url>` keeps your explicit app choice). With no `MISE_BROWSER`
  set, both are pure pass-throughs.
- `bin/mise-browser-wrapper` dispatches on the spec:
  - `flatpak:<app-id>` (Linux only) — launches the flatpak detached with `--file-forwarding`
    (`/app/bin/chrome` or `/app/bin/firefox` depending on the engine). For a single local file
    under the project root it forwards the whole project directory so relative links
    (e.g. `../blobs`) resolve.
  - anything else — `exec`s the executable with the original arguments.
  - Profile args follow the engine: Chrome gets `--profile-directory=<dir>`, Firefox gets
    `-P <name>`.
- `hooks/mise_env.lua` detects the engine from the spec and validates the profile at
  env-build time: Chrome names are resolved to a profile directory from `Local State`
  (`~/.var/app/<app>/config/google-chrome/Local State` for Linux flatpak,
  `~/.config/google-chrome/Local State` for Linux system,
  `~/Library/Application Support/Google/Chrome/Local State` for macOS); Firefox names are
  checked against `profiles.ini` (`~/.var/app/<app>/config/mozilla/firefox/profiles.ini` for
  flatpak, `~/.config/mozilla/firefox/profiles.ini` for Linux system, each falling back to the
  legacy `.mozilla/firefox` location; `~/Library/Application Support/Firefox/profiles.ini`
  for macOS). Resolution failures are
  deferred to open time (a bad profile does not break `mise env`).

## Limitations / future work

- **Windows (TODO)**: the plugin is a no-op there today. Per-project interception is not
  possible (`start` is a cmd builtin, GUI apps use ShellExecute), and cmd.exe cannot activate
  mise. The viable design is `$BROWSER`-only routing: set `BROWSER` directly to the browser
  executable with a `%s` placeholder and forward slashes (Windows `Popen` runs without a
  shell, so script wrappers fail), plus profile resolution from
  `%LOCALAPPDATA%\Google\Chrome\User Data\Local State`.
- Profile support covers Chrome and Firefox. Other Chromium-based flatpaks (e.g. Brave,
  Edge) use different `Local State` paths and can be added in the hook + wrapper.
- Executable specs are a single command; arguments are not parsed from the spec.

## License

[MIT](LICENSE)