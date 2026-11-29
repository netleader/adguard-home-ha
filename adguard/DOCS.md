# Home Assistant App: AdGuard Home (Self-Updating)

[AdGuard Home](https://adguard.com/en/adguard-home/overview.html) is a
network-wide software for blocking ads & tracking.

This app tracks upstream AdGuard Home stable releases automatically via GitHub
Actions, verifies release SHA-256 checksums, runs an automated per-architecture
container smoke test (`amd64` and `aarch64`), and publishes multi-arch images
to GHCR.

## Key Differences from the Community App

- **Always up to date:** Tracks `AdguardTeam/AdGuardHome` v1.0+ stable releases
  automatically.
- **Accessible configuration:** `AdGuardHome.yaml` is stored in Home Assistant's
  `/addon_configs/<8-char-repo-hash>_adguard/AdGuardHome.yaml`
  (`addon_config:rw`), while query logs, stats, and filter caches stay in
  `/data/adguard` (`querylog.*` and `filters/*` are excluded from HA backups).
- **Home Assistant >= 2026.11 required** for the built-in AdGuard Home
  integration (AdGuard Home v1.0 removed legacy HTTP API endpoints).

## Installation

1. Ensure your Home Assistant host has a **static IP address** and static
   upstream DNS servers configured under *Settings -> System -> Network*.
   Note: On networks using dynamic IPv6 SLAAC/privacy addresses, an IP change
   requires an app restart to update `dns.bind_hosts`.
2. Install and start this app.
3. Click **Open Web UI** (Ingress) or enable **Show in sidebar**.
4. Optional: Enable **Auto update** in Home Assistant if you want updates
   installed automatically once built and smoke-tested.

## Migrating from `hassio-addons/app-adguard-home`

1. Create a Home Assistant partial backup of the existing *AdGuard Home* app
   and download it.
2. Extract `data/adguard/AdGuardHome.yaml` from the backup archive.
   *(Note: query logs, statistics, and sessions are not migrated — only your
   configuration.)*
3. If your `AdGuardHome.yaml` comes from a standalone install with `users:`
   configured, set `users: []` before importing when using Home Assistant
   Ingress (AdGuard Home v1.0's login redirect targets `/login.html`, which
   leaves the Ingress subpath). For direct access with Home Assistant auth,
   NGINX handles authentication automatically.
4. Stop the old *AdGuard Home* app and disable **Start on boot** so port `53`
   is free (keep it installed temporarily as a fallback).
5. Install this app and start it once so
   `/addon_configs/<8-char-repo-hash>_adguard/` is created, then stop it.
6. Copy your backed-up `AdGuardHome.yaml` into
   `/addon_configs/<8-char-repo-hash>_adguard/AdGuardHome.yaml` and start this
   app again.
7. Verify DNS resolution and check the Home Assistant AdGuard Home integration
   (auto-discovered on `127.0.0.1:45158`).

## Configuration Notes

- **TLS & `force_https`:** If you enable TLS inside AdGuard Home (e.g. for DoT
  or DoH), this app automatically sets `tls.force_https: false` on startup so
  Home Assistant's internal integration on `http://127.0.0.1:45158` is not
  redirected to a certificate mismatch. NGINX still terminates HTTPS for
  optional direct external access (`80/tcp`).
- `log_level`: Controls log verbosity (`debug` also enables AdGuard Home `--verbose`).
- `ssl`, `certfile`, `keyfile`: TLS settings for optional direct access on port `80/tcp` (does not affect Ingress).
- `leave_front_door_open`: Disables Home Assistant auth on the optional direct port (not recommended).
- `safebrowsing_block_host` / `parental_block_host`: Optional overrides written to `filtering.*` in `AdGuardHome.yaml`.
