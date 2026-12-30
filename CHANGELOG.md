# Changelog

Notable changes to OpenShelf. The Node.js server and the Blood port are versioned separately.

## [OpenShelf Blood 1.2.2 - Security update](https://github.com/Marusame00/OpenShelf/releases/tag/blood-v1.2.2) (2026-12-29)

Hardening release from a static blood-scanner review; no exploitable vulnerability was found.

- Thumbnail converters run from absolute paths resolved once at startup, with no shell, and relative source paths are rejected.
- Thumbnail cache keys use two seeded xxHash64 digests instead of SHA-1; legacy cache files are removed at startup, so thumbnails regenerate once after updating.
- SSDP bind capabilities are scoped and documented; the stable UDN keeps SHA-1 and is pinned by a test.
- Blood toolchain pinned in `package.blood` (now 0.0.26; the original 1.2.2 build used 0.0.25) and the compiler's `.blood/` store is git-ignored.
- blood-scanner score 85/100 for the rebuilt downloads (75/100 for the original 1.2.2 build), up from 68/100 in 1.2.1, with no high or critical findings.
- Downloads rebuilt with Blood 0.0.26 on 2026-12-29; no feature or behaviour changes.
- The Node.js OpenShelf version is unchanged at 1.2.0.
