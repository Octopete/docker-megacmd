#!/bin/bash
# Container start-up: adapt the MEGA user to PUID/PGID, then run the MEGAcmd
# server in the foreground as that user.
set -euo pipefail

PUID="${PUID:-99}"
PGID="${PGID:-100}"
UMASK="${UMASK:-000}"
SCREENDIR="${SCREENDIR:-/run/screen-mega}"

log() { echo "[megacmd] $*"; }

# Time zone (Unraid passes TZ automatically).
if [ -n "${TZ:-}" ] && [ -f "/usr/share/zoneinfo/${TZ}" ]; then
    ln -snf "/usr/share/zoneinfo/${TZ}" /etc/localtime
    echo "${TZ}" > /etc/timezone
fi

# Group: reuse an existing group with that GID, otherwise renumber "users".
if getent group "${PGID}" >/dev/null; then
    GROUP_NAME="$(getent group "${PGID}" | cut -d: -f1)"
else
    groupmod -o -g "${PGID}" users
    GROUP_NAME=users
fi
usermod -o -u "${PUID}" -g "${PGID}" mega >/dev/null 2>&1 || true

log "Running as MEGA user uid=${PUID} gid=${PGID} (${GROUP_NAME}), umask ${UMASK}"

# Config directory must belong to the MEGA user (session, settings, socket).
mkdir -p /config/.megaCmd
chown "${PUID}:${PGID}" /config
chown -R "${PUID}:${PGID}" /config/.megaCmd

# Screen socket directory, kept off the share (sockets and FUSE shares don't mix well).
mkdir -p "${SCREENDIR}"
chown "${PUID}:${PGID}" "${SCREENDIR}"
chmod 700 "${SCREENDIR}"

# Never chown the download share recursively; only warn if it is not writable.
if ! su-exec "${PUID}:${PGID}" test -w /downloads; then
    log "WARNING: /downloads is not writable for uid ${PUID}. Check the share permissions or PUID/PGID."
fi

umask "${UMASK}"
cd /downloads
export HOME=/config USER=mega LOGNAME=mega
log "Starting MEGAcmd server"
exec su-exec "${PUID}:${PGID}" mega-cmd-server
