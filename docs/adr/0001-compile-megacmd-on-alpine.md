# Compile MEGAcmd from source on Alpine

MEGA ships official MEGAcmd packages for Ubuntu/Debian, which would have been the low-maintenance choice. We instead compile a pinned MEGAcmd release from source in a multi-stage build on Alpine, so the runtime image stays small and carries no compilers. We accept that Alpine/musl is not officially tested by MEGA and that builds are slow (vcpkg builds all dependencies, 30–60 minutes), which is why builds run in GitHub Actions and version bumps arrive as pull requests rather than happening automatically.
