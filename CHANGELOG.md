# Changelog

Notable changes to OpenShelf. The Node.js server and the Blood port are versioned separately.

## [OpenShelf Blood 1.2.3 - Rebuild on Blood 0.0.26](https://github.com/Marusame00/OpenShelf/releases/tag/blood-v1.2.3) (2026-12-29)

Maintenance rebuild on a newer Blood toolchain; no new features or behaviour changes.

- Rebuilt with Blood 0.0.26; `package.blood` and the pinned packages (`package.lock`) moved to 0.0.26. No source changes were needed.
- `LICENSE`, `README.md` and `SECURITY.md` copied into `blood/` so the blood-scanner sees them.
- The Node.js OpenShelf version is unchanged at 1.2.0.

## [OpenShelf Blood 1.2.2 - Security update](https://github.com/Marusame00/OpenShelf/releases/tag/blood-v1.2.2) (2026-12-29)

Hardening release from a static blood-scanner review; no exploitable vulnerability was found.

- Thumbnail converters run from absolute paths resolved once at startup, with no shell, and relative source paths are rejected.
- Thumbnail cache keys use two seeded xxHash64 digests instead of SHA-1; legacy cache files are removed at startup, so thumbnails regenerate once after updating.
- SSDP bind capabilities are scoped and documented; the stable UDN keeps SHA-1 and is pinned by a test.
- Blood toolchain pinned to 0.0.25 and the compiler's `.blood/` store is git-ignored.
- blood-scanner score 75/100, up from 68/100, with no high or critical findings.
- The Node.js OpenShelf version is unchanged at 1.2.0.
