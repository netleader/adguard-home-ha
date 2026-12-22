# Changelog

## 1.0.3

- Update AdGuard Home to `v1.0.3`
- Upstream release notes: https://github.com/AdguardTeam/AdGuardHome/releases/tag/v1.0.3

## 1.0.2

- Update AdGuard Home to `v1.0.2`
- Upstream release notes: https://github.com/AdguardTeam/AdGuardHome/releases/tag/v1.0.2

## 1.0.1

- Update AdGuard Home to `v1.0.1`
- Upstream release notes: https://github.com/AdguardTeam/AdGuardHome/releases/tag/v1.0.1

## 1.0.0

- Initial release with AdGuard Home `v1.0.0` (redesigned web UI and Go 1.27.4)
- Updated startup flags for AdGuard Home v1.0 (`--web-addr 127.0.0.1:45158`)
- Exposed `AdGuardHome.yaml` in Home Assistant `/addon_configs/` (`addon_config:rw`)
- Added SHA-256 verification for upstream binary downloads
- Added automated upstream release monitoring, smoke testing, and multi-arch GHCR builds
- Release notes: https://github.com/AdguardTeam/AdGuardHome/releases/tag/v1.0.0
