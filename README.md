# docker-megacmd

[MEGAcmd](https://mega.io/cmd) together with GNU `screen` in a small Alpine image, made for **Unraid**.
Open the container's console, run `mega-get <link>` and the file lands on your array, owned by
`nobody:users` like everything else on your shares.

- Works without a MEGA account. Logging in is optional and only needed for your own transfer quota or cloud drive.
- The Unraid console automatically runs as the MEGA user (`PUID`/`PGID`), never as root.
- Long downloads keep running in `screen` windows after you close the console.

Image: `ghcr.io/octopete/megacmd` (amd64)

## Install on Unraid

The template is in [`unraid/megacmd.xml`](unraid/megacmd.xml). Until the app is listed in Community Applications,
copy it once onto the flash drive from the Unraid terminal:

```bash
wget -O /boot/config/plugins/dockerMan/templates-user/my-MEGAcmd.xml \
  https://raw.githubusercontent.com/Octopete/docker-megacmd/main/unraid/megacmd.xml
```

(If the repository is private, copy the file over SMB to `flash/config/plugins/dockerMan/templates-user/my-MEGAcmd.xml` instead.)

Then **Docker → Add Container → Template → MEGAcmd**, check the paths and click **Apply**.

| Setting | Container | Default | Purpose |
| --- | --- | --- | --- |
| Downloads | `/downloads` | `/mnt/user/downloads/mega` | Where `mega-get` stores files; the console starts here |
| Config | `/config` | `/mnt/user/appdata/megacmd` | MEGAcmd session and settings |
| `PUID` | | `99` | Owner of new files (99 = nobody) |
| `PGID` | | `100` | Group of new files (100 = users) |
| `UMASK` | | `000` | Permission mask for new files and folders (`000` = everyone may read and write) |
| `TZ` | | set by Unraid | Time zone for log timestamps |

## Usage

Click the container icon → **Console**. You land in `/downloads` as the MEGA user.

```bash
mega-get 'https://mega.nz/file/XXXX#KEY'          # download into the current folder
mega-get 'https://mega.nz/folder/XXXX#KEY' movies/ # download into a subfolder
mega-transfers                                    # show running transfers
```

### Long downloads with screen

```bash
screen -S big-download      # open a new window
mega-get 'https://mega.nz/file/XXXX#KEY'
# detach with Ctrl-A, then D. You can close the console now.

screen -ls                  # list windows
screen -r big-download      # reattach
```

### Optional: log in to MEGA

Anonymous downloads have a small transfer quota. With an account (especially Pro) your own quota applies:

```bash
mega-login you@example.com          # asks for password (and 2FA code if enabled)
mega-whoami
mega-logout                         # ends the session and removes it from /config
```

The session is stored in `/config` and survives container restarts and updates. No password is ever stored in
the template.

### File permissions

New files belong to `PUID:PGID` (default `nobody:users`, the Unraid standard) and get their mode from `UMASK`. With the
default `000`, downloaded files are `666` and folders `777`, so every user can read, change and delete them over SMB.
Use `UMASK=002` to keep write access to owner and group only (`664`/`775`), or `022` for `644`/`755`.

Stock MEGAcmd ignores the umask and creates every download as `600`/`700`, readable only by its owner. This image
patches that (see `patches/`). `mega-permissions` shows the defaults in effect. Change them with `UMASK` rather than
`mega-permissions -s`, which MEGAcmd only restores after a login.

Files downloaded with an older version of this image keep their old mode. Fix them once with Unraid's
**Tools → New Permissions** or, on the Unraid host:

```bash
chmod -R a+rwX /mnt/user/downloads/mega
```

### Container restarts

Restarting or updating the container ends all `screen` windows and running `mega-get` commands. Start interrupted
downloads again by hand. When you are logged in, MEGAcmd may resume some transfers on its own.

### Versions and rollback

The template uses `latest`, which always points to the newest release. Every release also gets a fixed tag
`<megacmd-version>-r<N>`, for example `2.7.1-r1`; see the [releases](../../releases) for what changed in each one.
To stay on a release or go back to an older one, edit the container in Unraid and set **Repository** to
`ghcr.io/octopete/megacmd:2.7.1-r1`. Set it back to `ghcr.io/octopete/megacmd:latest` to follow updates again.

### Root shell

The console always switches to the MEGA user. If you really need root, open a terminal on the Unraid host and run:

```bash
docker exec -it -e MEGA_STAY_ROOT=1 MEGAcmd bash
```

Avoid running `mega-*` commands as root: they would start a second MEGAcmd server with its own session and create
root-owned files.

## Development

```bash
docker build -t megacmd:dev .
tests/smoke-test.sh megacmd:dev
```

- The MEGAcmd version is pinned in the `Dockerfile` (`ARG MEGACMD_VERSION`). A weekly workflow opens a pull request
  when MEGA publishes a newer Linux release. For that it needs **Settings → Actions → General → Workflow permissions →
  Allow GitHub Actions to create and approve pull requests**. Pull requests opened by that workflow do not trigger the
  build by themselves; the image is built and tested when the change reaches `main`.
- Every push to `main` that changes the image (`Dockerfile`, `root/`, `patches/`) builds, smoke-tests and publishes a
  new release `<megacmd-version>-r<N>`, for example `2.7.1-r1`. `N` starts at 1 for each MEGAcmd version and counts up
  with every release of it. The same image is also tagged `<megacmd-version>` and `latest`, and a GitHub release with
  the merged pull requests is created. **Actions → Build image → Run workflow** on `main` publishes a release by hand.
- After the first publish, set the package to public once: GitHub → your profile → **Packages → megacmd →
  Package settings → Change visibility → Public**.
- Design notes: [`CONTEXT.md`](CONTEXT.md) (glossary) and [`docs/adr/`](docs/adr/).

MEGAcmd is © Mega Limited and licensed under its own terms; this repository only packages it.
