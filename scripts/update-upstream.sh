#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
DOCKERFILE="${REPO_ROOT}/adguard/Dockerfile"
CONFIG_YAML="${REPO_ROOT}/adguard/config.yaml"
CHANGELOG="${REPO_ROOT}/adguard/CHANGELOG.md"

REQUESTED_VERSION="${REQUESTED_VERSION:-latest}"
FORCE_UPDATE="${FORCE_UPDATE:-false}"

write_output() {
    local key="${1}"
    local value="${2}"
    if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
        echo "${key}=${value}" >> "${GITHUB_OUTPUT}"
    fi
}

# 1. Resolve target AdGuard Home release version
if [[ "${REQUESTED_VERSION}" == "latest" ]]; then
    version_json="$(curl --fail --silent --show-error --location --retry 3 --retry-delay 5 \
        "https://static.adtidy.org/adguardhome/release/version.json")"
    target_version="$(jq -er '.version' <<< "${version_json}")"
    # Enforce stable-only release tags for automatic 'latest' resolution
    if [[ ! "${target_version}" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        echo "Refusing non-stable version from release feed: ${target_version}" >&2
        exit 1
    fi
else
    target_version="${REQUESTED_VERSION}"
    if [[ "${target_version}" != v* ]]; then
        target_version="v${target_version}"
    fi
    if [[ ! "${target_version}" =~ ^v[0-9]+\.[0-9]+\.[0-9]+([-.][0-9A-Za-z.]+)?$ ]]; then
        echo "Invalid version format: ${target_version}" >&2
        exit 1
    fi
fi

current_version="$(sed -n 's/^ARG ADGUARD_HOME_VERSION="\([^"]*\)"/\1/p' "${DOCKERFILE}")"
if [[ -z "${current_version}" ]]; then
    echo "Failed to read current ADGUARD_HOME_VERSION from ${DOCKERFILE}" >&2
    exit 1
fi

echo "Current AdGuard Home version: ${current_version}"
echo "Target  AdGuard Home version: ${target_version}"

# 2. SemVer comparison (prevents accidental downgrades and prevents scheduled runs from reverting a newer manual beta)
cmp_result="$(python3 - "${current_version}" "${target_version}" <<'PY'
import re, sys

def parse_semver(raw: str):
    v = raw.lstrip("v")
    m = re.match(r"^(\d+)\.(\d+)\.(\d+)(?:-(.+))?$", v)
    if not m:
        raise SystemExit(f"Cannot parse version: {raw}")
    major, minor, patch = int(m.group(1)), int(m.group(2)), int(m.group(3))
    pre = m.group(4)
    if pre is None:
        return (major, minor, patch, 1, ())
    parts = []
    for token in pre.split("."):
        if token.isdigit():
            parts.append((0, int(token)))
        else:
            parts.append((1, token))
    return (major, minor, patch, 0, tuple(parts))

cur = parse_semver(sys.argv[1])
tgt = parse_semver(sys.argv[2])
if tgt > cur:
    print("gt")
elif tgt == cur:
    print("eq")
else:
    print("lt")
PY
)"

if [[ "${cmp_result}" == "eq" && "${FORCE_UPDATE}" != "true" ]]; then
    echo "Already up to date (${current_version}). Nothing to do."
    write_output "updated" "false"
    exit 0
fi

if [[ "${cmp_result}" == "lt" && "${FORCE_UPDATE}" != "true" ]]; then
    if [[ "${REQUESTED_VERSION}" == "latest" ]]; then
        echo "Current version (${current_version}) is ahead of latest stable (${target_version}); skipping without downgrade."
        write_output "updated" "false"
        exit 0
    fi
    echo "Refusing downgrade from ${current_version} to ${target_version}. Re-run with force=true to allow." >&2
    exit 1
fi

# 3. Download and parse official checksums.txt for the target release
checksums_url="https://github.com/AdguardTeam/AdGuardHome/releases/download/${target_version}/checksums.txt"
echo "Fetching checksums from ${checksums_url}..."
checksums="$(curl --fail --silent --show-error --location --retry 3 --retry-delay 5 "${checksums_url}")"

sha_amd64="$(awk '$2 == "./AdGuardHome_linux_amd64.tar.gz" || $2 == "AdGuardHome_linux_amd64.tar.gz" { print $1; exit }' <<< "${checksums}")"
sha_arm64="$(awk '$2 == "./AdGuardHome_linux_arm64.tar.gz" || $2 == "AdGuardHome_linux_arm64.tar.gz" { print $1; exit }' <<< "${checksums}")"

if [[ ! "${sha_amd64}" =~ ^[0-9a-f]{64}$ ]]; then
    echo "Failed to extract valid amd64 SHA-256 checksum from checksums.txt" >&2
    exit 1
fi
if [[ ! "${sha_arm64}" =~ ^[0-9a-f]{64}$ ]]; then
    echo "Failed to extract valid arm64 SHA-256 checksum from checksums.txt" >&2
    exit 1
fi

# 4. Compute Home Assistant app version using AwesomeVersion-compatible 4th segment (e.g. 1.0.0.1 > 1.0.0)
current_app_version="$(sed -n 's/^version: "\([^"]*\)"/\1/p' "${CONFIG_YAML}")"
if [[ -z "${current_app_version}" ]]; then
    echo "Failed to read current version from ${CONFIG_YAML}" >&2
    exit 1
fi

app_version="$(python3 - "${target_version}" "${current_version}" "${current_app_version}" "${FORCE_UPDATE}" <<'PY'
import re, sys

target_ver, current_ver, current_app_ver, force = sys.argv[1:5]
base = target_ver.lstrip("v")

if target_ver == current_ver and force == "true":
    # Forced rebuild of same upstream version: bump 4th numeric segment (AwesomeVersion: 1.0.0.1 > 1.0.0)
    m = re.match(r"^" + re.escape(base) + r"\.(\d+)$", current_app_ver)
    if m:
        print(f"{base}.{int(m.group(1), 10) + 1}")
    else:
        print(f"{base}.1")
else:
    print(base)
PY
)"

echo "Updating app files to version ${app_version} (AdGuard Home ${target_version})..."

# 5. Update Dockerfile
python3 - "${DOCKERFILE}" "${target_version}" "${sha_amd64}" "${sha_arm64}" <<'PY'
import pathlib, re, sys

path, ver, sha_amd64, sha_arm64 = sys.argv[1:5]
text = pathlib.Path(path).read_text(encoding="utf-8")

replacements = [
    (r'^ARG ADGUARD_HOME_VERSION="[^"]*"$', f'ARG ADGUARD_HOME_VERSION="{ver}"'),
    (r'^ARG ADGUARD_HOME_SHA256_AMD64="[^"]*"$', f'ARG ADGUARD_HOME_SHA256_AMD64="{sha_amd64}"'),
    (r'^ARG ADGUARD_HOME_SHA256_ARM64="[^"]*"$', f'ARG ADGUARD_HOME_SHA256_ARM64="{sha_arm64}"'),
]
for pattern, repl in replacements:
    new_text, count = re.subn(pattern, repl, text, count=1, flags=re.MULTILINE)
    if count != 1:
        raise SystemExit(f"Expected 1 match for {pattern}, got {count}")
    text = new_text

pathlib.Path(path).write_text(text, encoding="utf-8")
PY

# 6. Update config.yaml
python3 - "${CONFIG_YAML}" "${app_version}" <<'PY'
import pathlib, re, sys

path, app_ver = sys.argv[1:3]
text = pathlib.Path(path).read_text(encoding="utf-8")
new_text, count = re.subn(r'^version: "[^"]*"$', f'version: "{app_ver}"', text, count=1, flags=re.MULTILINE)
if count != 1:
    raise SystemExit(f"Expected 1 match for version in {path}, got {count}")
pathlib.Path(path).write_text(new_text, encoding="utf-8")
PY

# 7. Prepend CHANGELOG.md entry (whole-line header check so 1.1.0 is not matched inside 1.1.0-b.1)
python3 - "${CHANGELOG}" "${app_version}" "${target_version}" <<'PY'
import pathlib, re, sys

path, app_ver, target_ver = sys.argv[1:4]
p = pathlib.Path(path)
existing = p.read_text(encoding="utf-8") if p.exists() else "# Changelog\n"
header_pattern = re.compile(r"^## " + re.escape(app_ver) + r"$", re.MULTILINE)
if not header_pattern.search(existing):
    entry = (
        f"## {app_ver}\n\n"
        f"- Update AdGuard Home to `{target_ver}`\n"
        f"- Upstream release notes: https://github.com/AdguardTeam/AdGuardHome/releases/tag/{target_ver}\n\n"
    )
    if existing.startswith("# Changelog\n\n"):
        updated = "# Changelog\n\n" + entry + existing[len("# Changelog\n\n"):]
    elif existing.startswith("# Changelog\n"):
        updated = "# Changelog\n\n" + entry + existing[len("# Changelog\n"):]
    else:
        updated = "# Changelog\n\n" + entry + existing
    p.write_text(updated, encoding="utf-8")
PY

write_output "updated" "true"
write_output "target_version" "${target_version}"
write_output "app_version" "${app_version}"
echo "Successfully updated files to ${app_version}."
