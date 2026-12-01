#!/bin/bash

# rclone-conf.sh
# Script to collect and deploy rclone configuration, keys, and optional systemd user units safely.

set -euo pipefail

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ARCHIVE_NAME="rclone-conf.tar"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
RCLONE_DIR="$CONFIG_HOME/rclone"
CONF_FILE="$RCLONE_DIR/rclone.conf"
SYSTEMD_USER_DIR="$CONFIG_HOME/systemd/user"
SYSTEMD_UNITS=("rclone-backup.service" "rclone-backup.timer")
STEP_DELAY="${STEP_DELAY:-1}"
WITH_SYSTEMD=false

# Colors for output
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m' # No Color

pause() {
    sleep "$STEP_DELAY"
}

usage() {
    echo "Usage: $0 {--collect|--deploy} [--with-systemd]"
    echo ""
    echo "Options:"
    echo "  --collect       Create a tar archive (rclone-conf.tar) of your rclone config."
    echo "  --deploy        Extract the archive and restore rclone config with correct permissions."
    echo "  --with-systemd  Also collect/deploy user systemd units (rclone-backup.service & .timer)."
    echo "                  Units are NEVER auto-enabled or started on deploy."
    exit 1
}

do_collect() {
    echo -e "${GREEN}Collecting rclone configuration...${NC}"
    pause

    if [ ! -f "$CONF_FILE" ]; then
        echo -e "${RED}Error: $CONF_FILE not found.${NC}"
        echo "Please ensure rclone is configured before running this."
        exit 1
    fi

    # Create a temporary directory structure relative to $HOME
    TEMP_DIR=$(mktemp -d)
    trap 'rm -rf "$TEMP_DIR"' EXIT

    mkdir -p "$TEMP_DIR/.config/rclone"
    cp "$CONF_FILE" "$TEMP_DIR/.config/rclone/"
    echo "Included rclone.conf in archive."
    pause

    local files_to_archive=(".config/rclone/rclone.conf")

    # Also copy exclude.txt if it exists (optional but recommended)
    EXCLUDE_FILE="$RCLONE_DIR/exclude.txt"
    if [ -f "$EXCLUDE_FILE" ]; then
        cp "$EXCLUDE_FILE" "$TEMP_DIR/.config/rclone/"
        files_to_archive+=(".config/rclone/exclude.txt")
        echo "Included exclude.txt in archive."
        pause
    fi

    # Optionally collect systemd user unit files
    if [ "$WITH_SYSTEMD" = true ]; then
        local found_units=0
        mkdir -p "$TEMP_DIR/.config/systemd/user"

        for unit in "${SYSTEMD_UNITS[@]}"; do
            local unit_path="$SYSTEMD_USER_DIR/$unit"
            if [ -f "$unit_path" ]; then
                cp "$unit_path" "$TEMP_DIR/.config/systemd/user/"
                files_to_archive+=(".config/systemd/user/$unit")
                echo "Included $unit in archive."
                found_units=$((found_units + 1))

                if [[ "$unit" == *.service ]] && grep -qE '/home/[^/[:space:]"'"'"']+' "$unit_path"; then
                    echo -e "${YELLOW}Tip: $unit contains a hardcoded /home/<user> path. Consider using systemd's %h specifier for portability.${NC}"
                fi
                pause
            else
                echo -e "${YELLOW}Warning: $unit_path not found; skipping.${NC}"
            fi
        done

        if [ "$found_units" -eq 0 ]; then
            echo -e "${RED}Error: --with-systemd was specified, but no rclone-backup unit files were found in $SYSTEMD_USER_DIR.${NC}"
            exit 1
        fi
    fi

    # Create the tar archive in the current directory with restricted permissions
    echo "Creating archive $ARCHIVE_NAME with secure permissions (600)..."
    (
        umask 077
        tar -cf "$ARCHIVE_NAME" -C "$TEMP_DIR" "${files_to_archive[@]}"
    )
    chmod 600 "$ARCHIVE_NAME"
    pause

    echo -e "${GREEN}Success! Archive created: $(pwd)/$ARCHIVE_NAME${NC}"
    echo -e "${YELLOW}Store this file securely (e.g., in a password manager or encrypted USB).${NC}"
    echo -e "${YELLOW}If you lose this file, your encrypted backups are unrecoverable.${NC}"
}

do_deploy() {
    echo -e "${GREEN}Deploying rclone configuration...${NC}"
    pause

    local archive_path="$ARCHIVE_NAME"
    if [ ! -f "$archive_path" ] && [ -f "$SCRIPT_DIR/$ARCHIVE_NAME" ]; then
        archive_path="$SCRIPT_DIR/$ARCHIVE_NAME"
    fi

    if [ ! -f "$archive_path" ]; then
        echo -e "${RED}Error: $ARCHIVE_NAME not found in current directory or $SCRIPT_DIR.${NC}"
        echo "Please copy the archive from your safe storage first."
        exit 1
    fi

    # Check if rclone dir exists, create if not
    mkdir -p "$RCLONE_DIR"

    # Back up existing config if present
    if [ -f "$CONF_FILE" ]; then
        local backup_file
        backup_file="${CONF_FILE}.bak.$(date +%Y%m%d%H%M%S)"
        (
            umask 077
            cp "$CONF_FILE" "$backup_file"
        )
        chmod 600 "$backup_file"
        echo -e "${YELLOW}Existing config backed up to: $backup_file${NC}"
        pause
    fi

    # Extract into a staging dir for BSD/GNU tar portability
    TEMP_DIR=$(mktemp -d)
    trap 'rm -rf "$TEMP_DIR"' EXIT

    echo "Extracting files from $archive_path..."
    tar -xf "$archive_path" -C "$TEMP_DIR"
    pause

    # Verify conf file was extracted
    if [ ! -f "$TEMP_DIR/.config/rclone/rclone.conf" ]; then
        echo -e "${RED}Error: Extraction failed. rclone.conf not found in archive.${NC}"
        exit 1
    fi

    (
        umask 077
        cp "$TEMP_DIR/.config/rclone/rclone.conf" "$CONF_FILE"
        if [ -f "$TEMP_DIR/.config/rclone/exclude.txt" ]; then
            cp "$TEMP_DIR/.config/rclone/exclude.txt" "$RCLONE_DIR/exclude.txt"
        fi
    )

    # Set strict permissions (only readable by owner)
    echo "Setting secure permissions (600)..."
    chmod 600 "$CONF_FILE"
    pause

    # Check if archive contains systemd user units
    local archive_has_systemd=false
    for unit in "${SYSTEMD_UNITS[@]}"; do
        if [ -f "$TEMP_DIR/.config/systemd/user/$unit" ]; then
            archive_has_systemd=true
            break
        fi
    done

    local deployed_systemd=false
    if [ "$WITH_SYSTEMD" = true ]; then
        if [ "$(uname -s)" != "Linux" ]; then
            echo -e "${YELLOW}Warning: --with-systemd is only supported on Linux; skipping systemd unit files.${NC}"
            pause
        elif [ "$archive_has_systemd" = false ]; then
            echo -e "${YELLOW}Warning: --with-systemd was specified, but no systemd unit files were found in $archive_path.${NC}"
            pause
        else
            mkdir -p "$SYSTEMD_USER_DIR"
            for unit in "${SYSTEMD_UNITS[@]}"; do
                local src_unit="$TEMP_DIR/.config/systemd/user/$unit"
                local dst_unit="$SYSTEMD_USER_DIR/$unit"
                if [ -f "$src_unit" ]; then
                    if [ -f "$dst_unit" ]; then
                        local unit_backup
                        unit_backup="${dst_unit}.bak.$(date +%Y%m%d%H%M%S)"
                        cp "$dst_unit" "$unit_backup"
                        echo -e "${YELLOW}Existing $unit backed up to: $unit_backup${NC}"
                    fi
                    cp "$src_unit" "$dst_unit"
                    chmod 644 "$dst_unit"
                    echo "Restored $dst_unit (disabled; not started)."
                    deployed_systemd=true

                    if [[ "$unit" == *.service ]] && grep -qE '/home/[^/[:space:]"'"'"']+' "$dst_unit"; then
                        echo -e "${YELLOW}Warning: $dst_unit contains a hardcoded /home/<user> path. Verify it matches your current home ($HOME) or switch to %h.${NC}"
                    fi
                fi
            done
            pause
        fi
    elif [ "$archive_has_systemd" = true ]; then
        echo -e "${YELLOW}Note: Systemd unit files were found in the archive but skipped. Pass --with-systemd to deploy them.${NC}"
        pause
    fi

    echo -e "${GREEN}Success! Configuration restored.${NC}"
    echo ""
    echo "Next steps:"
    echo "  1. Test live remote connectivity with: rclone lsd drive-crypt:"
    echo -e "  2. ${YELLOW}Once confirmed, remove or move $archive_path to secure storage.${NC}"

    if [ "$deployed_systemd" = true ]; then
        echo ""
        echo -e "${RED}IMPORTANT — Systemd Backup Timer Safety Warning:${NC}"
        echo -e "  ${YELLOW}The systemd unit files were restored DISABLED and were NOT started.${NC}"
        echo -e "  ${RED}DO NOT enable rclone-backup.timer on a fresh/wiped machine before restoring your files!${NC}"
        echo "  Because rclone-backup.service runs 'rclone sync' and the timer uses Persistent=true,"
        echo "  enabling it too early can mirror an empty home directory and DELETE your cloud backup."
        echo ""
        echo "  Before enabling automated backups:"
        echo "    1. Restore your files from the remote first (if setting up a new/wiped machine)."
        echo "    2. Review $SYSTEMD_USER_DIR/rclone-backup.service (remote name, paths/%h, exclude.txt)."
        echo "    3. Run a manual dry-run first:"
        echo "       rclone sync ~ drive-crypt: --exclude-from ~/.config/rclone/exclude.txt --dry-run"
        echo "    4. Only enable the timer on ONE primary machine per remote:"
        echo "       systemctl --user daemon-reload"
        echo "       systemctl --user enable --now rclone-backup.timer"
        echo "       systemctl --user status rclone-backup.timer rclone-backup.service"
    fi
}

# Main Logic
ACTION=""

if [ $# -eq 0 ]; then
    usage
fi

while [ $# -gt 0 ]; do
    case "$1" in
        --collect)
            if [ -n "$ACTION" ]; then
                usage
            fi
            ACTION="collect"
            ;;
        --deploy)
            if [ -n "$ACTION" ]; then
                usage
            fi
            ACTION="deploy"
            ;;
        --with-systemd)
            WITH_SYSTEMD=true
            ;;
        -h|--help)
            usage
            ;;
        *)
            usage
            ;;
    esac
    shift
done

if [ -z "$ACTION" ]; then
    usage
fi

case "$ACTION" in
    collect)
        do_collect
        ;;
    deploy)
        do_deploy
        ;;
esac
