# docker-megacmd

A container image for Unraid that provides MEGAcmd and GNU screen, so a person can download files from MEGA straight onto a share of their NAS.

## Language

**MEGA user**:
The unprivileged account inside the container (set by `PUID`/`PGID`) that runs the MEGAcmd server, every console shell and every download.
_Avoid_: container user, app user, abc

**Console**:
The shell opened through the Unraid Docker menu's "Console" entry; it always lands as the **MEGA user**, never as root.
_Avoid_: terminal, web terminal, exec shell

**Download directory**:
The NAS folder mapped to `/downloads`, where `mega-get` places files by default and where the **Console** starts.
_Avoid_: target folder, output dir, data dir

**Config directory**:
The appdata folder mapped to `/config` that holds the MEGAcmd session and settings across container updates.
_Avoid_: appdata (when meaning the container side), home

**Session**:
A MEGA account login created once with `mega-login` and kept in the **Config directory**; optional, since public links download without one.
_Avoid_: account, credentials, auth

**Screen window**:
A named GNU screen session in which a long-running command (typically `mega-get`) keeps running after the **Console** is closed; lost on container restart.
_Avoid_: tab, background job

**Template**:
The Unraid container definition XML (paths, variables, icon) published through Community Applications; kept in the separate `unraid-templates` repo, while its icon stays here.
_Avoid_: compose file, config
