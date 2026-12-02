# AdGuard Home — Self-Updating Home Assistant App

Own, self-maintaining Home Assistant App repository for **AdGuard Home v1.0+**,
independent of third-party maintainers.

## Features

- **Automatic upstream tracking:** GitHub Actions checks
  `https://static.adtidy.org/adguardhome/release/version.json` every 24 hours
  for new stable releases (and on demand via *Actions -> Check Upstream Release
  -> Run workflow*).
- **Per-architecture smoke tests before publishing:** Every release is verified
  with its official SHA-256 checksum, built natively for `amd64` and `aarch64`,
  and smoke-tested on **both architectures** (binary version, v0.107 schema
  migration check, AdGuard Home v1.0 `--web-addr` startup, HTTP `/control/status`,
  live DNS resolution, `filtering.*` block host options, and NGINX Ingress/SSL/auth
  templates) **before** pushing to GHCR or updating `main`.
- **Zero-race automated releases:** On the automated update path, multi-arch
  images and the signed OCI manifest are pushed to
  `ghcr.io/netleader/adguard-home-ha` *before* `main` is updated. If a build or
  smoke test fails, `main` stays untouched and a GitHub Issue is opened
  automatically.
- **Native Home Assistant integration:** Supports Ingress, HA Auth, Supervisor
  auto-discovery (`adguard`), `addon_config:rw` (`/addon_configs/`), and HA's
  built-in **Auto update** toggle.

## First-Time GitHub Setup

1. Push `main` to the **public** repository `netleader/adguard-home-ha`.
2. Let the initial `Builder` workflow finish (publishes `ghcr.io/netleader/adguard-home-ha`).
3. Ensure the GitHub Container Registry packages under your account
   (`adguard-home-ha`, `amd64-adguard-home-ha`, `aarch64-adguard-home-ha`) are
   set to **Public** so Home Assistant Supervisor can pull images without
   authentication.
4. Keep `main` free of branch-protection rules that block `github-actions[bot]`
   pushes, so `check-upstream.yaml` can promote tested releases automatically.
5. **Recommended (Renovate + 60-day schedule keepalive):** Install the free
   [Renovate GitHub App](https://github.com/apps/renovate) on this repository.
   `.github/renovate.json` keeps `ghcr.io/hassio-addons/base` and pinned GitHub
   Actions fresh (which also keeps repository activity well inside GitHub's
   60-day scheduled-workflow inactivity window). After merging a base-image
   update, run *Check Upstream Release* with `force: true` to publish a new app
   revision (`1.0.0.1`) so Home Assistant offers the updated base image.

## Adding to Home Assistant

1. Open **Settings -> Apps -> App Store -> ⋮ -> Repositories**.
2. Add `https://github.com/netleader/adguard-home-ha`.
3. Install **AdGuard Home** from your repository.
4. (Optional) Enable **Auto update** on the app's Info page.

## Manual / On-Demand Update

Go to **Actions -> Check Upstream Release -> Run workflow**:
- `version: latest` — immediately checks for and publishes the latest stable release.
- `version: v1.0.0` + `force: true` — rebuilds the current upstream version with
  an incremented 4th segment (`1.0.0.1`, `1.0.0.2`, …) so Home Assistant
  Supervisor detects and offers the update (useful after base-image or script
  changes).
- Downgrades are refused unless `force: true` is set; scheduled `latest` runs
  never downgrade a manually installed newer version.

## License

MIT — based on [hassio-addons/app-adguard-home](https://github.com/hassio-addons/app-adguard-home)
(Copyright Franck Nijhof). See [LICENSE.md](LICENSE.md).
