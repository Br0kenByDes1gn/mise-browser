# mise-browser

A [mise environment plugin](https://mise.jdx.dev/env-plugin-development.html) that routes
the system opener (`xdg-open` on Linux, `open` on macOS) and `$BROWSER` to a browser you
choose **per project directory** — a flatpak app (e.g. Chrome with a specific profile) or a
regular system executable.

Inside a project that enables it, anything that opens a URL or HTML file (CLI tools,
`python -m webbrowser`, `npm open`, scripts calling `xdg-open`/`open`, …) uses the configured
browser. Outside the project, nothing changes.

## Platform support

| Platform | Opener shim | `$BROWSER` | Chrome profiles | flatpak specs |
| -------- | ----------- | ---------- | --------------- | ------------- |
| Linux    | `xdg-open`  | yes        | flatpak + system Chrome | yes   |
| macOS    | `open`      | yes        | system Chrome   | —             |
| Windows  | — (TODO)    | — (TODO)   | — (TODO)        | —             |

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

`profile` is the Chrome profile's **display name** — the name shown in the profile picker
(avatar icon in the toolbar) or at `chrome://settings/manageProfile`, e.g. `Work` or `Personal`.
It is not the profile directory (`Default`, `Profile 3`); the plugin resolves the name to the
directory from the browser's `Local State`. The profile must already exist — create it in
Chrome via the profile picker → **Add**.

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
| `profile`        | `MISE_BROWSER_PROFILE`  | Chrome profile display name (flatpak/system Chrome, for now)   |

Exported by the plugin when a browser is configured:

| Var                          | Value                                             |
| ---------------------------- | ------------------------------------------------- |
| `BROWSER`                    | `mise-browser-wrapper`                            |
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
  - `flatpak:<app-id>` (Linux only) — launches the flatpak detached with `--file-forwarding`.
    For a single local file under the project root it forwards the whole project directory so
    relative links (e.g. `../blobs`) resolve. With a profile, it passes `--profile-directory=`.
  - anything else — `exec`s the executable with the original arguments, plus
    `--profile-directory=` when a Chrome profile was resolved.
- `hooks/mise_env.lua` resolves the Chrome profile name to a profile directory from
  `Local State` at env-build time: `~/.var/app/<app>/config/google-chrome/Local State`
  (Linux flatpak), `~/.config/google-chrome/Local State` (Linux system),
  `~/Library/Application Support/Google/Chrome/Local State` (macOS). Resolution failures are
  deferred to open time (a bad profile does not break `mise env`).

## Limitations / future work

- **Windows (TODO)**: the plugin is a no-op there today. Per-project interception is not
  possible (`start` is a cmd builtin, GUI apps use ShellExecute), and cmd.exe cannot activate
  mise. The viable design is `$BROWSER`-only routing: set `BROWSER` directly to the browser
  executable with a `%s` placeholder and forward slashes (Windows `Popen` runs without a
  shell, so script wrappers fail), plus profile resolution from
  `%LOCALAPPDATA%\Google\Chrome\User Data\Local State`.
- Profile support currently covers Chrome only (flatpak `com.google.Chrome` on Linux, system
  Chrome on Linux/macOS); the `Local State` paths and `/app/bin/chrome` binary are
  Chrome-specific. Other Chromium flatpaks, Firefox, and other browsers can be added in the
  hook + wrapper.
- Executable specs are a single command; arguments are not parsed from the spec.

## License

[MIT](LICENSE)