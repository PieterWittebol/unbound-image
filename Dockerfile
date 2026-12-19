# syntax=docker/dockerfile:1
FROM alpine:3.25@sha256:deacde40308b959536d03736c06b3d40e090189155a25fe244ec5c606cf9dc2e AS build

ARG UNBOUND_VERSION=1.26.3
ARG UNBOUND_URL=https://nlnetlabs.nl/downloads/unbound/unbound-${UNBOUND_VERSION}.tar.gz
ARG UNBOUND_ASC_URL=https://nlnetlabs.nl/downloads/unbound/unbound-${UNBOUND_VERSION}.tar.gz.asc

# hadolint ignore=DL3018
RUN apk add --no-cache build-base openssl-dev libevent-dev expat-dev gnupg wget

SHELL ["/bin/ash", "-o", "pipefail", "-c"]
WORKDIR /src
COPY keys/nlnetlabs-g2.asc /keys/nlnetlabs-g2.asc

# Only the NLnet Labs release key G2 is trusted: a dedicated keyring, checked
# with gpgv, and the fingerprint must match before the tarball is verified.
RUN set -eux; \
    wget -q -O unbound.tar.gz "${UNBOUND_URL}"; \
    wget -q -O unbound.tar.gz.asc "${UNBOUND_ASC_URL}"; \
    gpg --dearmor < /keys/nlnetlabs-g2.asc > /keys/trusted.gpg; \
    fprs="$(gpg --show-keys --with-colons /keys/nlnetlabs-g2.asc | awk -F: '/^fpr:/ {print $10}')"; \
    [ "$fprs" = "231018690C4D903EF419146AA144323DEAACDF45" ]; \
    gpgv --keyring /keys/trusted.gpg unbound.tar.gz.asc unbound.tar.gz; \
    tar xzf unbound.tar.gz --strip-components=1; \
    ./configure \
      --prefix=/usr \
      --sysconfdir=/etc \
      --with-libevent \
      --with-ssl \
      --without-pythonmodule \
      --without-pyunbound \
      --disable-dnscrypt \
      --disable-systemd \
      --without-libnghttp2 \
      --without-libngtcp2 \
      --disable-static; \
    make -j"$(nproc)"; \
    make install DESTDIR=/out

# Assemble the runtime filesystem with its own apk database, so Trivy still
# sees the OS and packages but the image has no busybox, no shell and no apk.
FROM alpine:3.25@sha256:deacde40308b959536d03736c06b3d40e090189155a25fe244ec5c606cf9dc2e AS rootfs

# `apk --root ... add` installs the newest packages from the repository at
# build time, so the weekly rebuild picks up fixes published after the pinned
# base digest.
# hadolint ignore=DL3018
RUN apk --root /rootfs --initdb --no-cache \
      --keys-dir /etc/apk/keys --repositories-file /etc/apk/repositories \
      add alpine-release musl libevent libssl3 libcrypto3 libexpat \
      ca-certificates-bundle dnssec-root \
 && mkdir -p /rootfs/run/unbound /rootfs/etc/unbound/unbound.conf.d /rootfs/usr/sbin \
 && printf 'root:x:0:0:root:/root:/sbin/nologin\nunbound:x:5335:5335:unbound:/etc/unbound:/sbin/nologin\n' > /rootfs/etc/passwd \
 && printf 'root:x:0:\nunbound:x:5335:\n' > /rootfs/etc/group \
 && chown 5335:5335 /rootfs/run/unbound

COPY --from=build /out/usr/sbin/unbound /out/usr/sbin/unbound-checkconf /out/usr/sbin/unbound-control /rootfs/usr/sbin/
COPY rootfs/etc/unbound/unbound.conf /rootfs/etc/unbound/unbound.conf

FROM scratch

ARG UNBOUND_VERSION=1.26.3
ARG SOURCE_URL=""
ARG REVISION=""
# Passed by the build: --build-arg BASE_DIGEST=<digest from the FROM line>
ARG BASE_DIGEST

LABEL org.opencontainers.image.source="${SOURCE_URL}" \
      org.opencontainers.image.revision="${REVISION}" \
      org.opencontainers.image.version="${UNBOUND_VERSION}" \
      org.opencontainers.image.base.digest="${BASE_DIGEST}"

COPY --from=rootfs /rootfs /

USER 5335:5335
EXPOSE 5335/tcp 5335/udp
ENTRYPOINT ["unbound", "-d", "-c", "/etc/unbound/unbound.conf"]
HEALTHCHECK --interval=10s --timeout=3s --start-period=5s --retries=3 CMD ["unbound-control", "status"]
