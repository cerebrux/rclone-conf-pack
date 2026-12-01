# Rclone Config Packer

A lightweight Bash script to safely:
- back up
- and restore your `rclone` configuration (`~/.config/rclone/rclone.conf`), optional `exclude.txt`, and optional Linux `--user` systemd backup units (`rclone-backup.service` & `rclone-backup.timer`), to other Linux/macOS machines.

## Why I created this script?

Before formatting a disk, reinstalling an OS, or switching to a new machine, you need a safe way to carry your `rclone` remotes, OAuth tokens, and encryption keys with you. Without `rclone.conf`, an encrypted cloud backup is unrecoverable.

I built `rclone-conf-pack` (based on the article [Encrypted Backup Home to Google Drive using RClone on Ubuntu/Debian](https://cerebrux.net/2026/11/25/encrypted-backup-home-google-drive-rclone-ubuntu-debian/)) for that exact workflow:
1. Run `--collect` (optionally with `--with-systemd`) on the old system to pack `rclone.conf` (and `exclude.txt` / user systemd units) into a single `600`-permission archive.
2. Save `rclone-conf.tar` to a secure USB drive or password manager, then format the disk or set up the new machine.
3. Install `rclone` and `git` on the fresh system, clone this repo, copy `rclone-conf.tar` into the same directory as `rclone-conf.sh`, and run `--deploy` (optionally with `--with-systemd`) to restore your settings.
4. Browse and restore your files and folders from the remote using the commands in the [Cheatsheet](#useful-rclone-cheatsheet).
5. **Only after** your files are restored and verified, re-enable the systemd backup timer (if using automated backups).

## Features

- **`--collect`**: Packages `~/.config/rclone/rclone.conf` (and `~/.config/rclone/exclude.txt`, if present) into `rclone-conf.tar` with `600` permissions.
- **`--deploy`**: Extracts `rclone-conf.tar` into `$HOME/.config/rclone/`, backs up any existing `rclone.conf`, and enforces owner-only (`600`) permissions on `rclone.conf`.
- **`--with-systemd`** *(opt-in, Linux only)*: Also includes or restores `~/.config/systemd/user/rclone-backup.service` and `~/.config/systemd/user/rclone-backup.timer`. Existing unit files are backed up on deploy, and units are **never** auto-enabled or started.
- **No `sudo` required**: Operates strictly within your user home directory.

## Requirements

- `bash`
- `tar`
- [`rclone`](https://rclone.org/)
- `systemd` *(only if using `--with-systemd` on Linux)*

## Installation

```bash
git clone https://github.com/cerebrux/rclone-conf-pack.git
cd rclone-conf-pack
chmod +x rclone-conf.sh
```

## Usage

```text
Usage: ./rclone-conf.sh {--collect|--deploy} [--with-systemd]

Options:
  --collect       Create a tar archive (rclone-conf.tar) of your rclone config.
  --deploy        Extract the archive and restore rclone config with correct permissions.
  --with-systemd  Also collect/deploy user systemd units (rclone-backup.service & .timer).
                  Units are NEVER auto-enabled or started on deploy.
```

### Step 1: Collect (on your main machine)

Run this in the directory where you want to save the backup archive:

```bash
# Config + exclude.txt only
./rclone-conf.sh --collect

# Config + exclude.txt + user systemd units (rclone-backup.service & .timer)
./rclone-conf.sh --collect --with-systemd
```

- **Result:** Creates `rclone-conf.tar` with `600` permissions.
- **Action:** Move this file to a secure location (such as a password manager attachment or an encrypted USB drive). **Do not** upload it to unencrypted cloud storage or commit it to Git.

> **Portability tip for `rclone-backup.service`:** Replace hardcoded `/home/<username>` paths with systemd's `%h` specifier, `/tmp/rclone-backup.lock` with `%t/rclone-backup.lock`, and invoke `flock`/`rclone` via `/usr/bin/env` so the unit works cleanly across different Linux usernames and install paths:
> ```ini
> [Unit]
> Description=Encrypted Mirror Backup %h to Google Drive
> After=network-online.target
> Wants=network-online.target
>
> [Service]
> Type=oneshot
> ExecStartPre=-/bin/sh -c 'mkdir -p "%h/.local/share"; f="%h/.local/share/rclone-backup.log"; [ -f "$f" ] && [ "$(wc -c < "$f")" -gt 5242880 ] && mv -f "$f" "$f.old" || true'
> ExecStart=/usr/bin/env flock -n -E 0 %t/rclone-backup.lock rclone sync %h drive-crypt: \
>   --exclude-from %h/.config/rclone/exclude.txt \
>   --fast-list \
>   --delete-excluded \
>   --skip-links \
>   --transfers=4 \
>   --checkers=8 \
>   --drive-chunk-size=64M \
>   --log-level=INFO \
>   --log-file=%h/.local/share/rclone-backup.log
> ```

### Step 2: Deploy (on the new machine)

1. Install `rclone` if it is not already installed (example for Debian/Ubuntu-based systems):
   ```bash
   sudo apt update && sudo apt install -y rclone
   ```
2. Copy the `rclone-conf.tar` file you saved in the collect step to the same directory as `rclone-conf.sh`.
3. Run the deploy command:
   ```bash
   # Restore rclone config (+ exclude.txt) only — recommended for secondary machines or restore-only use
   ./rclone-conf.sh --deploy

   # Restore rclone config AND user systemd units (Linux only; units remain disabled)
   ./rclone-conf.sh --deploy --with-systemd
   ```
   *(If the archive contains systemd units and you omit `--with-systemd`, they are safely skipped.)*
4. Verify your configuration works:
   ```bash
   rclone lsd drive-crypt:
   ```
   *(Replace `drive-crypt:` with the name of your configured remote.)*

## What to Do Next After Deployment

Once `--deploy` completes:

1. **Test live remote connectivity** to confirm authentication and decryption work:
   ```bash
   rclone listremotes
   rclone lsd drive-crypt:
   ```
2. **Secure or remove `rclone-conf.tar`** once verified — keep it only in secure offline/encrypted storage.
3. **If restoring onto a fresh/wiped machine**, restore your files from the remote *before* re-enabling any automated backup timer (see the warning below).

### Restoring & Re-enabling Systemd Backup Units (`--with-systemd`)

> **WARNING — Read before enabling `rclone-backup.timer`!**
>
> `--deploy --with-systemd` restores the unit files **disabled** and **does not start them**.
> - **Do NOT enable `rclone-backup.timer` on a fresh or empty machine before restoring your files.** Because `rclone-backup.service` runs `rclone sync` and the timer uses `Persistent=true`, enabling it too early can trigger immediately, mirror an empty home directory to Google Drive, and **permanently delete your remote backup**.
> - **Only enable the timer on ONE primary machine per remote.** Running `rclone sync` from two different machines against the same `drive-crypt:` remote will cause them to overwrite/delete each other's files.
> - **Check paths & username first.** Review `~/.config/systemd/user/rclone-backup.service` to verify the remote name, `exclude.txt` path, and that it uses `%h` (or matches your current `$HOME`) and a valid `rclone` binary path.

Once your home directory is restored and you have verified your setup:

1. Run a safe **dry-run** first to make sure nothing unexpected would be deleted on the remote:
   ```bash
   rclone sync ~ drive-crypt: --exclude-from ~/.config/rclone/exclude.txt --dry-run
   ```
2. Reload the user systemd daemon and enable the timer:
   ```bash
   systemctl --user daemon-reload
   systemctl --user enable --now rclone-backup.timer
   ```
3. Verify the timer and service status:
   ```bash
   systemctl --user status rclone-backup.timer rclone-backup.service
   systemctl --user list-timers rclone-backup.timer
   ```

### Useful `rclone` Cheatsheet

*(Replace `drive-crypt:` / `drive:` with your configured remote names.)*

#### Checking Size & Space

| Task | Command |
| :--- | :--- |
| Total size & file count of entire remote | `rclone size drive-crypt:` |
| Size of a specific folder | `rclone size drive-crypt:Documents` |
| Size of a specific file | `rclone ls drive-crypt:Documents/file.pdf` |
| Interactive disk-usage explorer (like `ncdu`) | `rclone ncdu drive-crypt:` |
| Cloud storage quota / free space | `rclone about drive:` |

#### Listing & Browsing

| Task | Command |
| :--- | :--- |
| List top-level folders only | `rclone lsd drive-crypt:` |
| List folders & files (1 level deep) | `rclone lsf drive-crypt:Documents` |
| List all files recursively with sizes | `rclone ls drive-crypt:Documents` |
| List files with size + timestamp | `rclone lsl drive-crypt:Documents` |
| Tree view (limited depth) | `rclone tree -L 2 drive-crypt:Documents` |
| Search by filename pattern | `rclone ls drive-crypt: --include "*report*"` |

#### Restoring / Downloading

| Task | Command |
| :--- | :--- |
| Preview a restore first (**safe dry run**) | `rclone copy drive-crypt:Documents ~/Restored/Documents --dry-run` |
| Download a folder with progress bar | `rclone copy drive-crypt:Documents ~/Restored/Documents -P` |
| Download a single file | `rclone copy drive-crypt:Documents/file.pdf ~/Downloads/ -P` |

#### Backing Up / Uploading

| Task | Command |
| :--- | :--- |
| Copy new/changed files (never deletes on remote) | `rclone copy ~/Documents drive-crypt:Documents -P` |
| Mirror folder (deletes removed files on remote) | `rclone sync ~/Documents drive-crypt:Documents -P` |
| Backup using your restored `exclude.txt` | `rclone sync ~ drive-crypt: --exclude-from ~/.config/rclone/exclude.txt --dry-run` |

> Always run `sync` with `--dry-run` first to preview any changes or deletions before applying them.

#### Comparing & Verifying

| Task | Command |
| :--- | :--- |
| Compare local folder vs remote (no changes made) | `rclone check ~/Documents drive-crypt:Documents` |
| Detailed diff of missing/changed files | `rclone check ~/Documents drive-crypt:Documents --combined -` |
| List configured remotes | `rclone listremotes` |

#### Useful Flags to Combine

- `-P` / `--progress` — live transfer progress & speed
- `--dry-run` / `-n` — simulate the command without changing anything
- `--max-depth 1` — limit how many folder levels deep to scan
- `--fast-list` — fewer API calls when scanning large trees (great for `size` / `sync`)
- `--bwlimit 5M` — cap bandwidth (e.g., 5 MiB/s)

## Security Notes

- **Protect `rclone-conf.tar`:** Your `rclone.conf` contains encryption keys and OAuth tokens. Anyone with access to the archive can access your remotes, and losing it can make encrypted backups unrecoverable.
- **Strict permissions:** Both the generated archive (`rclone-conf.tar`) and the restored `rclone.conf` are restricted to owner-only read/write (`chmod 600`).
- **Systemd units stay disabled on restore:** Even when using `--deploy --with-systemd`, backup timers are never enabled automatically so you can restore and verify your files first.
