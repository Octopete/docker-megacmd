# docker-megacmd

[MEGAcmd](https://mega.io/cmd) and GNU `screen` in a small Alpine image, made for **Unraid**.
Open the container's console, run `mega-get <link>` and the file lands on your array.

- Works without a MEGA account; logging in is optional.
- The console runs as `PUID`/`PGID` (default `nobody:users`), never as root.
- Long downloads keep running in `screen` after you close the console.

Image: `ghcr.io/octopete/megacmd` (amd64)

## Install on Unraid

Copy the [template](https://github.com/Octopete/unraid-templates/blob/main/templates/megacmd.xml) to the flash drive from the Unraid terminal:

```bash
wget -O /boot/config/plugins/dockerMan/templates-user/my-MEGAcmd.xml \
  https://raw.githubusercontent.com/Octopete/unraid-templates/main/templates/megacmd.xml
```

Then **Docker → Add Container → Template → MEGAcmd**, choose a folder for `/downloads` and click **Apply**.

| Setting | Default | Purpose |
| --- | --- | --- |
| `/downloads` | none, required | Where `mega-get` stores files; the console starts here |
| `/config` | `/mnt/user/appdata/megacmd` | MEGAcmd session and settings |
| `PUID` / `PGID` | `99` / `100` | Owner and group of new files (`nobody:users`) |
| `UMASK` | `000` | Permission mask for new files and folders |

## Usage

Click the container icon → **Console**.

```bash
mega-get 'https://mega.nz/file/XXXX#KEY'            # download into the current folder
mega-get 'https://mega.nz/folder/XXXX#KEY' movies/  # download into a subfolder
```

### Long downloads with screen

```bash
screen -S big-download      # open a new window, then start mega-get in it
                            # detach with Ctrl-A, then D
screen -ls                  # list windows
screen -r big-download      # reattach
```

### Optional: log in to MEGA

Anonymous downloads have a small transfer quota. Log in to use your own:

```bash
mega-login you@example.com  # asks for password (and 2FA code if enabled)
mega-logout                 # ends the session and removes it from /config
```

### File permissions

Stock MEGAcmd creates every download as `600`/`700`, readable only by its owner. This image is patched to follow
`UMASK` instead:

| `UMASK` | Files / folders | Write access |
| --- | --- | --- |
| `000` | `666` / `777` | everyone |
| `002` | `664` / `775` | owner and group |
| `022` | `644` / `755` | owner only |

## License

[MIT](LICENSE) for the files in this repository. MEGAcmd is © Mega Limited and comes under
[its own license](https://github.com/meganz/MEGAcmd/blob/master/LICENSE). The image includes the
license texts in `/usr/share/licenses/megacmd`. This project is not affiliated with MEGA.
