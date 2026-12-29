# syntax=docker/dockerfile:1
#
# MEGAcmd + GNU screen for Unraid.
# MEGAcmd is compiled from source on Alpine against Alpine's system libraries
# (see docs/adr/0001-compile-megacmd-on-alpine.md).

ARG ALPINE_VERSION=3.22

############################
# Build stage
############################
FROM alpine:${ALPINE_VERSION} AS build

RUN apk add --no-cache \
        build-base cmake samurai git pkgconf linux-headers \
        crypto++-dev libsodium-dev sqlite-dev curl-dev icu-dev openssl-dev \
        readline-dev pcre-dev libuv-dev zlib-dev c-ares-dev

# Pinned MEGAcmd release. Bumped by .github/workflows/megacmd-update.yml via pull request.
ARG MEGACMD_VERSION=2.8.1

RUN git clone --depth 1 --branch "${MEGACMD_VERSION}_Linux" \
        --recurse-submodules --shallow-submodules \
        https://github.com/meganz/MEGAcmd.git /src

WORKDIR /src

# Source fixes, see the header of each file in patches/:
#  - 0001: MEGAcmd ignores the umask and creates downloads with fixed modes
#    0600/0700, so other users (e.g. over SMB) cannot read them. Make the SDK
#    derive its defaults from the umask instead (UMASK=000 gives 0666/0777).
#  - 0002: idle threads of mega-cmd-server spin on musl and keep the CPU busy.
#  - 0003: net.cpp does not compile against OpenSSL 3.
COPY patches/ /patches/
RUN git apply --verbose /patches/*.patch

# Use Alpine's system libraries instead of vcpkg. MEGAcmd's CMakeLists clones
# vcpkg whenever VCPKG_ROOT does not exist, and only uses vcpkg if VCPKG_ROOT is
# "true" for CMake. A path ending in -NOTFOUND exists but counts as false.
#
# Small fixes needed for Alpine's system libraries:
#  - crypto++ ships its pkg-config file as libcryptopp.pc with prefix /usr/local;
#    the SDK looks for libcrypto++.
#  - pcrecpp and zlib are used directly but not linked by the system-library
#    code path, so they are appended to the link line.
#
# Thumbnail/preview generation (ffmpeg, pdfium, freeimage, mediainfo) and FUSE
# are disabled: they are not needed for downloading and would bloat the image.
RUN sed 's#^prefix=.*#prefix=/usr#' /usr/lib/pkgconfig/libcryptopp.pc > /usr/lib/pkgconfig/libcrypto++.pc \
    && mkdir /vcpkg-NOTFOUND \
    && cmake -B /build -G Ninja \
        -DVCPKG_ROOT=/vcpkg-NOTFOUND \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX=/ \
        "-DCMAKE_CXX_STANDARD_LIBRARIES=-lpcrecpp -lpcre -lz" \
        -DFULL_REQS=OFF \
        -DENABLE_MEGACMD_TESTS=OFF \
        -DENABLE_SDKLIB_WERROR=OFF \
        -DWITH_FUSE=OFF \
        -DUSE_FREEIMAGE=OFF \
        -DUSE_FFMPEG=OFF \
        -DUSE_PDFIUM=OFF \
        -DUSE_MEDIAINFO=OFF \
        -DENABLE_MEDIA_FILE_METADATA=OFF \
        -DUSE_LIBUV=ON \
        -DUSE_READLINE=ON \
    && cmake --build /build -j"$(nproc)" --target mega-cmd mega-cmd-server mega-exec \
    && DESTDIR=/install cmake --install /build \
    && mkdir -p /out/usr/bin /out/etc/bash_completion.d \
    && cp -a /install/usr/bin/mega-* /out/usr/bin/ \
    && cp /install/etc/bash_completion.d/megacmd_completion.sh /out/etc/bash_completion.d/ \
    && strip /out/usr/bin/mega-cmd /out/usr/bin/mega-cmd-server /out/usr/bin/mega-exec

# Licenses of MEGAcmd, its SDK and the third-party code bundled with the SDK. The
# BSD license requires them to ship with the binaries; mega-cmd itself is GPL
# (its text is in root/usr/share/licenses/megacmd/), so also say where the source is.
RUN out=/out/usr/share/licenses/megacmd \
    && mkdir -p "$out" \
    && cp LICENSE "$out/MEGAcmd-LICENSE" \
    && cp sdk/LICENSE "$out/MEGA-SDK-LICENSE" \
    && for f in sdk/third_party/*/LICENSE*; do \
           cp "$f" "$out/$(basename "$(dirname "$f")")-LICENSE" || exit 1; \
       done \
    && printf '%s\n' \
        "MEGAcmd ${MEGACMD_VERSION}, compiled from source with small patches." \
        "Source:  https://github.com/meganz/MEGAcmd/tree/${MEGACMD_VERSION}_Linux" \
        "Patches and build script: https://github.com/Octopete/docker-megacmd" \
        > "$out/SOURCE"

# Work out which shared libraries the binaries need, so the runtime stage can
# install exactly those packages.
RUN scanelf --needed --nobanner --format '%n#p' --recursive /out/usr/bin \
        | tr ',' '\n' | sort -u \
        | awk '{ print "so:" $1 }' > /runtime-deps.txt

############################
# Runtime stage
############################
FROM alpine:${ALPINE_VERSION}

ARG MEGACMD_VERSION=2.8.1
LABEL org.opencontainers.image.title="megacmd" \
      org.opencontainers.image.description="MEGAcmd with GNU screen, made for Unraid" \
      org.opencontainers.image.version="${MEGACMD_VERSION}"

COPY --from=build /runtime-deps.txt /tmp/runtime-deps.txt
RUN apk add --no-cache $(cat /tmp/runtime-deps.txt) \
        bash bash-completion screen su-exec shadow tini tzdata ca-certificates procps \
    && rm /tmp/runtime-deps.txt

COPY --from=build /out/usr/ /usr/
COPY --from=build /out/etc/ /etc/
COPY root/ /

RUN chmod 755 /usr/local/bin/* \
    # The MEGA user: unprivileged, home is the Config directory. UID/GID are
    # changed to PUID/PGID at start-up.
    && addgroup -g 100 -S users 2>/dev/null || true \
    && adduser -D -H -u 99 -G users -h /config -s /bin/bash mega \
    && mkdir -p /config /downloads \
    && chown mega:users /config /downloads

ENV PUID=99 \
    PGID=100 \
    UMASK=000 \
    TZ=Etc/UTC \
    SCREENDIR=/run/screen-mega \
    ENV=/root/.profile

VOLUME ["/config", "/downloads"]
WORKDIR /downloads

HEALTHCHECK --interval=60s --timeout=10s --start-period=30s --retries=3 \
    CMD pgrep -x mega-cmd-server >/dev/null || exit 1

ENTRYPOINT ["/sbin/tini", "--", "/usr/local/bin/entrypoint.sh"]
