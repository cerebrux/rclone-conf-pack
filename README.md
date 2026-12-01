# Rclone Config Packer

A lightweight Bash script to safely :
- back up
- and restore your `rclone` configuration (`~/.config/rclone/rclone.conf`) and optional `exclude.txt`, to other linux/macOS machines.

## Why I created this script?

Before formatting a disk, reinstalling an OS, or switching to a new machine, you need a safe way to carry your `rclone` remotes, OAuth tokens, and encryption keys with you. Without `rclone.conf`, an encrypted cloud backup is unrecoverable.

I built `rclone-conf-pack` (based on the article [Encrypted Backup Home to Google Drive using RClone on Ubuntu/Debian](https://cerebrux.net/2026/11/25/encrypted-backup-home-google-drive-rclone-ubuntu-debian/)) for that exact workflow:
1. Run `--collect` on the old system to pack `rclone.conf` (and `exclude.txt`) into a single `600`-permission archive.
2. Save `rclone-conf.tar` to a secure USB drive or password manager, then format the disk or set up the new machine.
3. Install `rclone` and `git` on the fresh system, clone this repo, copy the `rclone-conf.tar` file to the same directory as the one containing the `rclone-conf.sh` script. and run `--deploy` to restore your settings from `rclone-conf.tar`.
4. Browse and restore your files and folders from the remote using the commands in the [Cheatsheet](#useful-rclone-cheatsheet).

## Features

- **`--collect`**: Packages `~/.config/rclone/rclone.conf` (and `~/.config/rclone/exclude.txt`, if present) into `rclone-conf.tar` with `600` permissions.
- **`--deploy`**: Extracts `rclone-conf.tar` directly into `$HOME/.config/rclone/` and enforces owner-only (`600`) permissions on `rclone.conf`.
- **No `sudo` required**: Operates strictly within your user home directory.

## Requirements

- `bash`
- `tar`
- [`rclone`](https://rclone.org/)

## Installation

```bash
git clone https://github.com/cerebrux/rclone-conf-pack.git
cd rclone-conf-pack
chmod +x rclone-conf.sh
```

## Usage

```text
Usage: ./rclone-conf.sh {--collect|--deploy}

Options:
  --collect   Create a tar archive (rclone-conf.tar) of your rclone config.
  --deploy    Extract the archive and restore rclone config with correct permissions.
```

### Step 1: Collect (on your main machine)

Run this in the directory where you want to save the backup archive:

```bash
./rclone-conf.sh --collect
```

- **Result:** Creates `rclone-conf.tar` with `600` permissions.
- **Action:** Move this file to a secure location (such as a password manager attachment or an encrypted USB drive). **Do not** upload it to unencrypted cloud storage or commit it to Git.

### Step 2: Deploy (on the new machine)

1. Install `rclone` if it is not already installed (example for debian based systems):
   ```bash
   sudo apt update && sudo apt install -y rclone
   ```
2. Copy the `rclone-conf.tar` file you saved in the collect step to the same directory as the one containing the `rclone-conf.sh` script.
3. Run the deploy command:
   ```bash
   ./rclone-conf.sh --deploy
   ```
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
