# Security Policy

OpenShelf is a LAN-only media server. It has no user accounts and no authentication, so it should only run on a network you trust. This policy covers both builds in this repository: the Node.js server (`server.js`, `src/`) and OpenShelf Blood (`blood/`).

## Supported versions

Only the latest release of each build receives fixes:

| Build | Latest release |
|---|---|
| Node.js (`v1.2.0`) | https://github.com/Marusame00/OpenShelf/releases/tag/v1.2.0 |
| OpenShelf Blood (`blood-v1.2.1`) | https://github.com/Marusame00/OpenShelf/releases/tag/blood-v1.2.1 |

Older releases and unreleased commits are not supported.

## Reporting a vulnerability

Please do not put security details in a public issue.

1. Open an issue at https://github.com/Marusame00/OpenShelf/issues/new asking for a private way to get in touch. Say only that you have a security report; do not include vulnerability details, file paths, or proof-of-concept code in the issue.
2. The maintainer will reply in that issue with how to send the details privately.

Include in the private report:

- which build and version (Node.js or Blood, release tag or commit),
- operating system,
- steps to reproduce,
- what you expected and what happened,
- the impact you think it has.

This is a personal open-source project; there is no bug bounty and no guaranteed response time.

## Security model

- **Trusted network only.** Do not expose OpenShelf to the internet — no port forwarding, no public reverse proxy, no tunnel. Both builds are HTTP only; there is no HTTPS/TLS. Blood's HTTP library's TLS and cryptography are pre-alpha and unaudited, and Blood does not support HTTPS.
- **No authentication.** There are no accounts, passwords, tokens or sessions. The server binds to `0.0.0.0` (all interfaces) by default; use `--host 127.0.0.1` (or `OSHELF_HOST`, or the `host` config key) to restrict it to the same machine.
- **Anyone who can reach the port** can:
  - browse and stream every file under the configured library folders;
  - change sort preferences and the global default sort;
  - turn the thumbnail cache on or off, or clear it;
  - add or remove library folders through `/api/roots`. Adding a folder accepts any directory the server process can read, so anyone on the network can effectively read any file the server's user can read. Folders declared in the config file cannot be removed through the API, but new ones can still be added.
- **Path containment.** Requested paths are resolved against a configured library folder and rejected if they escape it (case-insensitive on Windows). Symlinks inside a library folder are followed, so a symlink pointing outside a folder is reachable; do not put such links in a library folder.
- **DLNA/UPnP** (SSDP on UDP 1900, ContentDirectory SOAP) serves the same library with the same lack of authentication.
- Files are served byte-for-byte with no transcoding. The only files OpenShelf generates are optional photo thumbnails in its cache folder.

## In scope

- Reading files outside the configured library folders by bypassing the path containment check (for example crafted paths or URLs).
- Writing, modifying or deleting files outside the sort store and thumbnail cache.
- Crashes, hangs or resource exhaustion caused by a remote request.
- Anything else that lets someone on the network do more than the model above allows.

## Out of scope

- Behaviour the model above allows on purpose: browsing, streaming, changing sorts, toggling thumbnails, or adding/removing library folders from a machine that can reach the port.
- The absence of HTTPS or authentication, or running the server on an untrusted network or the internet.
- Symlinks inside a library folder that point outside it.
- Vulnerabilities in Node.js, the Blood compiler/toolchain, the operating system, or other software OpenShelf runs alongside.
- Older releases than the latest of each build.
