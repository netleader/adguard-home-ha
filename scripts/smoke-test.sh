#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

NO_BUILD="false"
if [[ "${1:-}" == "--no-build" ]]; then
    NO_BUILD="true"
    shift
fi

IMAGE_TAG="${1:-adguard-home-ha:smoke-test}"

expected_version="$(sed -n 's/^ARG ADGUARD_HOME_VERSION="\([^"]*\)"/\1/p' "${REPO_ROOT}/adguard/Dockerfile")"
if [[ -z "${expected_version}" ]]; then
    echo "Failed to read ADGUARD_HOME_VERSION from adguard/Dockerfile" >&2
    exit 1
fi

if [[ "${NO_BUILD}" != "true" ]]; then
    host_arch="$(uname -m)"
    case "${host_arch}" in
        x86_64|amd64)
            BUILD_ARCH="amd64"
            ;;
        arm64|aarch64)
            BUILD_ARCH="aarch64"
            ;;
        *)
            echo "Unsupported host architecture for smoke test: ${host_arch}" >&2
            exit 1
            ;;
    esac

    echo "==> Building ${IMAGE_TAG} for ${BUILD_ARCH} (AdGuard Home ${expected_version})..."
    docker build \
        --build-arg "BUILD_ARCH=${BUILD_ARCH}" \
        --build-arg "BUILD_VERSION=${expected_version#v}" \
        --tag "${IMAGE_TAG}" \
        "${REPO_ROOT}/adguard"
fi

# Generate throwaway self-signed TLS cert on host to test direct.gtpl SSL + HA auth
ssl_tmp_dir="$(mktemp -d)"
cleanup_host() {
    rm -rf "${ssl_tmp_dir}"
}
trap cleanup_host EXIT

openssl req -x509 -newkey rsa:2048 -nodes \
    -keyout "${ssl_tmp_dir}/privkey.pem" \
    -out "${ssl_tmp_dir}/fullchain.pem" \
    -days 1 \
    -subj "/CN=localhost" >/dev/null 2>&1

echo "==> Running container smoke tests against ${IMAGE_TAG}..."
docker run --rm --entrypoint /bin/bash \
    -v "${ssl_tmp_dir}:/ssl:ro" \
    -e "EXPECTED_VERSION=${expected_version}" \
    -e "SUPERVISOR_TOKEN=smoke-test-token" \
    "${IMAGE_TAG}" \
    -euo pipefail -c '
echo "--- 1. Verify AdGuard Home binary and version ---"
actual_version="$(/opt/AdGuardHome/AdGuardHome --version)"
echo "Reported version: ${actual_version}"
if [[ "${actual_version}" != *"${EXPECTED_VERSION}"* ]]; then
    echo "ERROR: Expected version containing ${EXPECTED_VERSION}, got: ${actual_version}" >&2
    exit 1
fi

echo "--- 2. Verify runtime tools (yq, nginx, tempio, nslookup) ---"
yq --version
nginx -v
command -v tempio
command -v nslookup

echo "--- 3. Verify NGINX templates (Ingress + direct HTTP + direct SSL with HA auth) ---"
mkdir -p /etc/nginx/servers /run/nginx
printf "{\"port\":45158}" \
    | tempio -template /etc/nginx/templates/upstream.gtpl -out /etc/nginx/includes/upstream.conf
printf "{\"interface\":\"127.0.0.1\",\"port\":8099,\"protocol\":\"http\"}" \
    | tempio -template /etc/nginx/templates/ingress.gtpl -out /etc/nginx/servers/ingress.conf
printf "{\"certfile\":\"fullchain.pem\",\"keyfile\":\"privkey.pem\",\"leave_front_door_open\":true,\"port\":8080,\"protocol\":\"http\",\"ssl\":false}" \
    | tempio -template /etc/nginx/templates/direct.gtpl -out /etc/nginx/servers/direct.conf
nginx -t

# Test SSL + HA auth variant (requires a stub "supervisor" host entry for nginx upstream resolution)
printf "127.0.0.1 supervisor\n" >> /etc/hosts
printf "{\"certfile\":\"fullchain.pem\",\"keyfile\":\"privkey.pem\",\"leave_front_door_open\":false,\"port\":8443,\"protocol\":\"http\",\"ssl\":true}" \
    | tempio -template /etc/nginx/templates/direct.gtpl -out /etc/nginx/servers/direct.conf
nginx -t

echo "--- 4. Verify v0.107 (schema 29) config migration compatibility ---"
mkdir -p /tmp/migrate/config /tmp/migrate/work
cat <<EOF > /tmp/migrate/config/AdGuardHome.yaml
http:
  address: 127.0.0.1:45158
dns:
  bind_hosts:
    - 127.0.0.1
  port: 15354
  bootstrap_dns:
    - 1.1.1.1:53
schema_version: 29
EOF
/opt/AdGuardHome/AdGuardHome \
    --check-config \
    --config /tmp/migrate/config/AdGuardHome.yaml \
    --work-dir /tmp/migrate/work \
    --web-addr 127.0.0.1:45158 \
    --no-check-update

echo "--- 5. Verify live AdGuard Home v1.0 startup, HTTP API, DNS query, and filtering block hosts ---"
mkdir -p /tmp/smoke/config /tmp/smoke/work
cp /etc/adguard/AdGuardHome.yaml /tmp/smoke/config/AdGuardHome.yaml
yq --inplace e ".dns.port = 53" /tmp/smoke/config/AdGuardHome.yaml
yq --inplace e ".dns.bind_hosts = [\"127.0.0.1\"]" /tmp/smoke/config/AdGuardHome.yaml
yq --inplace e ".filtering.safebrowsing_block_host = \"sb.smoke.test\"" /tmp/smoke/config/AdGuardHome.yaml
yq --inplace e ".filtering.parental_block_host = \"parental.smoke.test\"" /tmp/smoke/config/AdGuardHome.yaml
yq --inplace e ".filtering.rewrites = [{\"domain\": \"smoke.test\", \"answer\": \"127.0.0.42\", \"enabled\": true}]" /tmp/smoke/config/AdGuardHome.yaml

/opt/AdGuardHome/AdGuardHome \
    --config /tmp/smoke/config/AdGuardHome.yaml \
    --work-dir /tmp/smoke/work \
    --web-addr 127.0.0.1:45158 \
    --no-check-update \
    > /tmp/smoke/agh.log 2>&1 &
agh_pid=$!

cleanup() {
    if kill -0 "${agh_pid}" 2>/dev/null; then
        kill -TERM "${agh_pid}" 2>/dev/null || true
        wait "${agh_pid}" 2>/dev/null || true
    fi
}
trap cleanup EXIT

ready="false"
for _ in $(seq 1 30); do
    if ! kill -0 "${agh_pid}" 2>/dev/null; then
        echo "ERROR: AdGuard Home exited prematurely!" >&2
        cat /tmp/smoke/agh.log >&2
        exit 1
    fi
    if curl --fail --silent --output /dev/null http://127.0.0.1:45158/; then
        ready="true"
        break
    fi
    sleep 1
done

if [[ "${ready}" != "true" ]]; then
    echo "ERROR: AdGuard Home did not become reachable on http://127.0.0.1:45158/" >&2
    cat /tmp/smoke/agh.log >&2
    exit 1
fi

status_json="$(curl --fail --silent http://127.0.0.1:45158/control/status)"
echo "Status endpoint response: ${status_json}"
if [[ "${status_json}" != *"\"version\":\"${EXPECTED_VERSION}\""* ]]; then
    echo "ERROR: /control/status did not report expected version ${EXPECTED_VERSION}" >&2
    exit 1
fi
if [[ "${status_json}" != *"\"running\":true"* ]]; then
    echo "ERROR: /control/status did not report running=true" >&2
    exit 1
fi

echo "--- 6. Verify live DNS resolution via AdGuard Home ---"
dns_out="$(nslookup -type=a smoke.test 127.0.0.1 2>&1)"
echo "${dns_out}"
if [[ "${dns_out}" != *"127.0.0.42"* ]]; then
    echo "ERROR: DNS query for smoke.test did not return 127.0.0.42" >&2
    exit 1
fi

echo "--- 7. Verify filtering block host options survive an AdGuard Home config rewrite ---"
curl --fail --silent --show-error \
    -X POST \
    -H "Content-Type: application/json" \
    -d "{\"enabled\":true,\"interval\":24}" \
    http://127.0.0.1:45158/control/filtering/config > /dev/null
sb_host="$(yq e ".filtering.safebrowsing_block_host" /tmp/smoke/config/AdGuardHome.yaml)"
parental_host="$(yq e ".filtering.parental_block_host" /tmp/smoke/config/AdGuardHome.yaml)"
if [[ "${sb_host}" != "sb.smoke.test" || "${parental_host}" != "parental.smoke.test" ]]; then
    echo "ERROR: Unexpected block hosts after rewrite: sb=${sb_host}, parental=${parental_host}" >&2
    exit 1
fi

echo "==> All smoke tests passed!"
'
