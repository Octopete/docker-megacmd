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
ARG MEGACMD_VERSION=2.7.1

RUN git clone --depth 1 --branch "${MEGACMD_VERSION}_Linux" \
        --recurse-submodules --shallow-submodules \
        https://github.com/meganz/MEGAcmd.git /src

WORKDIR /src

# MEGAcmd ignores the umask and creates downloads with fixed modes 0600/0700,
# so other users (e.g. over SMB) cannot read them. Make the SDK derive its
# defaults from the umask instead (UMASK=000 gives 0666/0777).
COPY patches/ /patches/
RUN git apply --verbose /patches/*.patch

# Use Alpine's system libraries instead of vcpkg. MEGAcmd's CMakeLists clones
# vcpkg whenever VCPKG_ROOT does not exist, and only uses vcpkg if VCPKG_ROOT is
# "true" for CMake. A path ending in -NOTFOUND exists but counts as false.
#
# Small fixes needed for Alpine's system libraries:
#  - crypto++ ships its pkg-config file as libcryptopp.pc with prefix /usr/local;
#    the SDK looks for libcrypto++.
#  - OpenSSL 3 defines the legacy locking-callback getters as NULL, which g++
#    refuses to negate in net.cpp; compare against nullptr instead.
#  - pcrecpp and zlib are used directly but not linked by the system-library
#    code path, so they are appended to the link line.
#  - The SDK's FileFlusher and TaskQueue sleep "forever" with
#    condition_variable::wait_until(steady_clock::time_point::max()). On musl,
#    libstdc++ has no pthread_cond_clockwait and converts the deadline to
#    system_clock, which overflows into the past: wait_until returns at once
#    and those threads spin, keeping every CPU core busy while idle. Sleep
#    until "now + 24h" instead, which behaves the same without overflowing.
#
# Thumbnail/preview generation (ffmpeg, pdfium, freeimage, mediainfo) and FUSE
# are disabled: they are not needed for downloading and would bloat the image.
RUN sed 's#^prefix=.*#prefix=/usr#' /usr/lib/pkgconfig/libcryptopp.pc > /usr/lib/pkgconfig/libcrypto++.pc \
    && sed -i \
        -e 's/!CRYPTO_get_locking_callback()/(CRYPTO_get_locking_callback() == nullptr)/' \
        -e 's/!CRYPTO_THREADID_get_callback()/(CRYPTO_THREADID_get_callback() == nullptr)/' \
        sdk/src/posix/net.cpp \
    && sed -i 's/\(std::chrono::\)\{0,1\}steady_clock::time_point::max()/(std::chrono::steady_clock::now() + std::chrono::hours(24))/' \
        sdk/src/file_service/file_flusher.cpp sdk/src/common/task_queue.cpp \
    && ! grep -n 'time_point::max()' sdk/src/file_service/file_flusher.cpp sdk/src/common/task_queue.cpp \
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

# Work out which shared libraries the binaries need, so the runtime stage can
# install exactly those packages.
RUN scanelf --needed --nobanner --format '%n#p' --recursive /out/usr/bin \
        | tr ',' '\n' | sort -u \
        | awk '{ print "so:" $1 }' > /runtime-deps.txt

############################
# Runtime stage
############################
FROM alpine:${ALPINE_VERSION}

ARG MEGACMD_VERSION=2.7.1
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
