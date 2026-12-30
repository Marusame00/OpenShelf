# AGENTS.md — OpenShelf

Instructions for any agent (human or AI) working in this repository.

## What this project is

OpenShelf is a lightweight, self-hosted media server: direct byte-for-byte HTTP
streaming (no transcoding), per-folder sort memory with inheritance, a web UI,
and DLNA/UPnP for smart TVs/consoles. Barebones by default; the one optional
extra is a size-capped photo thumbnail cache that can be switched off. Zero npm runtime dependencies, Node.js
>= 18 (ESM), Windows + Linux. See `README.md` for user-facing docs.

## Layout

| Path | Purpose |
|---|---|
| `server.js` | CLI entry point: parses config, starts HTTP server + UPnP |
| `src/config.js` | CLI flag / env var / JSON config-file parsing |
| `src/httpapp.js` | All HTTP routes: browse, sort API, ranged `/api/stream`, static UI |
| `src/library.js` | Lazy directory cache (TTL + mtime), file classification, sort functions |
| `src/sortstore.js` | Per-folder sort persistence: atomic JSON writes, orphan (rename/move) adoption |
| `src/probe.js` | Zero-dependency mp4/mkv duration probing |
| `src/thumbs.js` | Optional on-disk JPEG thumbnail cache: LRU size cap, on/off, clear (PowerShell/System.Drawing on Windows, ImageMagick elsewhere). Default dir is the per-user cache folder (`--thumbs-dir` / `OSHELF_THUMBS` to override) so no admin rights are needed |
| `src/upnp.js` | SSDP discovery, SOAP ContentDirectory `Browse`, unicast NOTIFY fallback |
| `public/` | Web UI: `index.html`, `app.js`, `style.css` — no build step, no framework |
| `start.bat` / `stop.bat` | Windows launchers (open browser / force-kill by PID) |
| `build/` | Windows packaging: `launcher.cs` (tray exe), `make-icon.ps1` + `pack-ico.js` (icon), `build-win.js` (portable zip), `openshelf.iss` (Inno Setup installer) |

## Build / check / run

- No build step and no package manager install (zero runtime deps). Syntax
  gate before manual testing: `for f in server.js src/*.js public/app.js; do node --check "$f"; done`
- Run: `node server.js --root <folder> --port 8090` then open
  `http://localhost:8090`.
- Windows convenience: `start.bat` (opens browser + serves), `stop.bat`
  (`taskkill /F /PID <pid>` on the server process).
- No automated test suite exists yet — verification is done with `curl`
  against `/api/stream` (Range/HEAD/empty-file edge cases) and manual UI/DLNA
  checks on real hardware (Xbox, Android). When adding tests, prefer Node's
  built-in `node:test` to keep the zero-dependency promise.
- Windows packaging (all optional, none needed to run from source):
  `powershell -File build/make-icon.ps1 && node build/pack-ico.js` then
  `csc.exe -target:winexe -win32icon:build/icon.ico -r:System.Windows.Forms.dll
  -r:System.Drawing.dll build/launcher.cs` (the in-box .NET Framework compiler,
  C# 5 syntax only), `node build/build-win.js` for the portable zip, and
  `ISCC.exe build/openshelf.iss` for the installer. `dist/` and the downloaded
  tooling are git-ignored.
- Blood packaging (alongside the JS builds, same tools):
  `csc.exe -target:winexe -win32icon:blood/icon.ico -r:System.Windows.Forms.dll
  -r:System.Drawing.dll -out:"build/out/OpenShelf Blood.exe" build/launcher-blood.cs`,
  `node build/build-blood-win.js` (portable folder + zip; renames the server to
  `openshelf-blood.exe` so the JS uninstaller's `taskkill /IM OpenShelf.exe`
  can't kill it, and bundles `vcruntime140.dll` app-local from the VS 2019
  BuildTools redist), then `ISCC.exe build/openshelf-blood.iss`. The Blood
  installer has its own AppId `{A3D9F1C7-6E2B-4B8A-9F5D-2C7E1A4B6D83}`, mutex
  `OpenShelf.Blood.Launcher.SingleInstance`, port 8095 and data dir
  `%LOCALAPPDATA%\OpenShelf-Blood`. Its replace path can be tested against a
  fake JS install without touching the real one via ISCC `/D` overrides:
  `AppIdGuid`, `DataDirName`, `JsAppId`, `JsFallbackDir`, `OutputBase`,
  `TestForceReplace` (forces replace in silent mode), plus `/O<dir>` for output.
  Never run the replace path against the real JS install in tests.

## Build (Blood)

The native port lives in `blood/` (package `openshelf`, entry `openshelf.main`,
sources in `blood/src/*.blood`, UI in `blood/public/`). It is a separate build
from the Node server and shares only `public/` assets and the packaging scripts
in `build/`.

Toolchain: Blood **0.0.26** (`blood --version`). Windows needs Clang 16+,
`lld-link`, the MSVC C++ libraries and the Windows SDK; if the linker reports
`could not open 'msvcrt.lib'`, point `LIB` (and `INCLUDE`) at the VS Build Tools
and Windows SDK `lib` folders. On this machine Blood is at
`C:\Users\marus\Blood-Language\blood\bin\blood.exe` and already on `PATH`.

```sh
cd blood
blood pkg fetch                      # materialise deps from package.lock
blood check                          # type/effect/service gate
blood lint                           # CI fails on errors only; warnings/advice are informational
blood test --engine vm               # pure tests, no linker needed (fastest inner loop)
blood test --engine native           # disk/network tests, needs the native toolchain
blood build                          # -> blood/openshelf.exe
blood build --release -o openshelf   # what the Linux CI builds
```

`blood/package.lock` pins every dependency (`http`, `image`, `html`, `schedule`,
`tls`, `tls.io`) to `anomalyco/blood` commit `5e39bf1d` (tag `v0.0.26`). Bump it
with `blood pkg update` when moving the toolchain, and keep `version:` in
`package.blood` in step with the release tag — the Linux/macOS workflows read it
with `sed` to name the archives.

Smoke test (what CI runs against the built binary, Linux and macOS):

```sh
bash blood/ci/smoke.sh "$PWD/blood/openshelf.exe" "$PWD/blood"
```

It starts the real binary on port 18095 (`SMOKE_PORT` to override) against a
temp data dir and media folder, then checks the UI, roots add/remove, browse,
sort persistence across a restart, full/Range/suffix/416/HEAD/0-byte streaming,
thumbnails, `device.xml`, SOAP `Browse` and (best effort) SSDP. Needs `python3`
and, on Linux, ImageMagick `convert`/`identify`; macOS uses the built-in `sips`.

Windows packaging is in the section above (`build/launcher-blood.cs`,
`build/build-blood-win.js`, `build/openshelf-blood.iss`). `blood/*.exe`,
`blood/out/` and `blood/icon/` are git-ignored, so a build never dirties the tree.

Gotchas specific to the Blood build:

- **LAN-only.** `pkg/http`'s TLS and cryptography are pre-alpha and unaudited;
  do not expose the Blood server to the internet or add HTTPS support without
  saying so in the README.
- **`public/` is resolved at runtime, not compiled in.** `resolve_public_dir`
  tries `cwd/blood/public`, `cwd/public`, `<exe>/../../public`,
  `<exe>/../public`, `<exe>/public`, then falls back to `cwd/public`. A packaged
  build must ship `public/` next to the exe (or one level up); running from the
  repo root works because of the first two candidates.
- **Default port 8095 and data dir `%LOCALAPPDATA%\OpenShelf-Blood`** for the
  packaged Blood build (the Node server uses 8090 and its own store) — keep them
  distinct so both can run side by side.
- **`pkg/` is vendored and read-only** — fix library behaviour upstream in Blood
  and re-fetch; never patch the fetched packages.
- Keep the port at parity with `src/*.js`: a route or setting added to the Node
  server needs the same behaviour in `blood/src/*.blood`, and the smoke script
  is the cheapest place to prove it.

## Conventions / gotchas (hard-won — see also the `zero-dep-media-server` skill)

- **Keep zero runtime dependencies.** Use only Node built-ins (`http`, `fs`,
  `dgram`, `crypto`, `path`). Do not add npm packages without discussing it —
  it's a stated project goal.
- **Every route/stream-sending helper must return a truthy value.** A
  falsy/undefined return makes the router fall through and write a second
  response → `ERR_HTTP_HEADERS_SENT`. `sendXml()` returns `true`; `send()` for
  streaming is `async` and resolves `true` only after the stream ends.
- **0-byte files**: `fs.createReadStream({start:0, end:-1})` throws
  `ERR_OUT_OF_RANGE`. `/api/stream` special-cases size-0 files with a direct
  `200`/`Content-Length: 0` response, for GET and Range alike. Don't regress
  this when touching `httpapp.js`'s streaming path.
- **Sort-store keys are canonical paths**: realpath, forward slashes,
  lowercase on Windows. Any new code reading/writing `sortstore.json` keys
  must normalize the same way or rename/case-sensitivity bugs reappear.
- **UPnP M-SEARCH must answer service-type searches** (`ContentDirectory:1`,
  `ConnectionManager:1`), not just device-type/`ssdp:all`/`rootdevice`/UDN —
  BubbleUPnP and similar strict clients search by service type; Xbox's
  client doesn't, so testing against one client hides gaps in the other.
- **WiFi multicast can silently fail** between a phone and this host even
  when unicast works fine. `OSHELF_PEERS` (space/comma-separated IPs) drives
  a periodic unicast SSDP NOTIFY to those addresses as the durable fallback —
  keep this working when touching `src/upnp.js`.
- `sortstore.json` at the repo root is a real runtime data file (not a
  fixture) — don't commit test-local versions over it; it's already
  `.gitignore`d pattern-wise where applicable, check before `git add -A`.
- **Thumbnail cache must stay optional.** Settings (`thumbsEnabled`, `thumbsMaxMb`) live in `sortstore.json` under `settings`; off means no generation, no
  `albumArtURI`/thumb `<res>` in Browse, and the `thumbs/` folder is cleared.
  Xbox "Set as background" needs thumbnails plus image `resolution` and a
  `DLNA.ORG_PN` profile in Browse; don't drop those.
- avi/webm duration probing is not implemented (documented roadmap item in
  README) — don't claim duration support for those formats.

## Git / release process

- Conventional incremental commits, one feature/fix per commit (see
  `git log` for the message style used through v1.0.0).
- Releases are tagged (`vX.Y.Z`) and published via the GitHub API with release
  notes; disclose AI assistance in the README (already present) and in
  release notes.
- Public repo: https://github.com/Marusame00/OpenShelf (MIT license).

## Roadmap (not yet started — see summary of prior work for details)

1. avi/webm duration probes
2. Optional metadata scraping hook (title, year, artwork)
3. WebDAV support reusing the existing browse/stream logic
4. Consider SQLite for the sort store if `sortstore.json` grows unwieldy
5. Config UI for roots/defaults without a restart
