# Unraid's "Console" opens a root shell. Hand interactive shells over to the
# MEGA user so MEGAcmd, screen and new files all run with the share's ownership.
# Set MEGA_STAY_ROOT=1 (docker exec -e MEGA_STAY_ROOT=1 ...) to keep a root shell.
if [ -t 0 ] && [ "$(id -u)" = "0" ] && [ -z "${MEGA_STAY_ROOT:-}" ]; then
    exec /usr/local/bin/mega-console
fi
