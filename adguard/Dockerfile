ARG BUILD_FROM=ghcr.io/hassio-addons/base:21.1.0
# hadolint ignore=DL3006
FROM ${BUILD_FROM}

ARG BUILD_ARCH
ARG TARGETARCH

# Set shell
SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# AdGuard Home upstream release (updated automatically by check-upstream workflow)
ARG ADGUARD_HOME_VERSION="v1.0.0"
ARG ADGUARD_HOME_SHA256_AMD64="19e023d98eb42eb1cdbfd6e4b6ebc937dade59e969506c62eafb3a3d6d2c1e4f"
ARG ADGUARD_HOME_SHA256_ARM64="f5c331d29580726179d3119c0464ddacd6fdcd487a0a9e108532f58fdf772604"

# Install runtime dependencies and verified AdGuard Home binary
# hadolint ignore=DL3018
RUN \
    apk add --no-cache \
        nginx \
        yq-go \
    \
    && effective_arch="${BUILD_ARCH:-${TARGETARCH:-}}" \
    && if [[ -z "${effective_arch}" ]]; then \
        echo "Neither BUILD_ARCH nor TARGETARCH is set" >&2; \
        exit 1; \
    fi \
    && case "${effective_arch}" in \
        aarch64|arm64) \
            ARCH="arm64"; \
            EXPECTED_SHA256="${ADGUARD_HOME_SHA256_ARM64}"; \
            ;; \
        amd64) \
            ARCH="amd64"; \
            EXPECTED_SHA256="${ADGUARD_HOME_SHA256_AMD64}"; \
            ;; \
        *) \
            echo "Unsupported architecture: ${effective_arch}" >&2; \
            exit 1; \
            ;; \
    esac \
    \
    && curl --fail --location --silent --show-error \
        "https://github.com/AdguardTeam/AdGuardHome/releases/download/${ADGUARD_HOME_VERSION}/AdGuardHome_linux_${ARCH}.tar.gz" \
        --output /tmp/AdGuardHome.tar.gz \
    && echo "${EXPECTED_SHA256}  /tmp/AdGuardHome.tar.gz" | sha256sum -c - \
    && tar -zxf /tmp/AdGuardHome.tar.gz -C /opt/ \
    && chmod a+x /opt/AdGuardHome/AdGuardHome \
    \
    && rm -fr \
        /etc/nginx \
        /tmp/*

# Copy root filesystem
COPY rootfs /

# Health check (start-period exceeds init-adguard's 300s network wait window)
HEALTHCHECK --interval=30s --timeout=5s --start-period=360s --retries=3 \
    CMD curl --fail --silent --output /dev/null http://127.0.0.1:45158 || exit 1

# Build arguments
ARG BUILD_DATE
ARG BUILD_DESCRIPTION
ARG BUILD_NAME
ARG BUILD_REF
ARG BUILD_REPOSITORY
ARG BUILD_VERSION

# Labels
LABEL \
    io.hass.name="${BUILD_NAME}" \
    io.hass.description="${BUILD_DESCRIPTION}" \
    io.hass.arch="${BUILD_ARCH}" \
    io.hass.type="app" \
    io.hass.version="${BUILD_VERSION}" \
    org.opencontainers.image.title="${BUILD_NAME}" \
    org.opencontainers.image.description="${BUILD_DESCRIPTION}" \
    org.opencontainers.image.licenses="MIT" \
    org.opencontainers.image.source="https://github.com/${BUILD_REPOSITORY}" \
    org.opencontainers.image.created="${BUILD_DATE}" \
    org.opencontainers.image.revision="${BUILD_REF}" \
    org.opencontainers.image.version="${BUILD_VERSION}"
