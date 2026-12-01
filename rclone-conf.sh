#!/bin/bash

# rclone-conf.sh
# Script to collect and deploy rclone configuration and keys safely.

set -euo pipefail

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ARCHIVE_NAME="rclone-conf.tar"
RCLONE_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/rclone"
CONF_FILE="$RCLONE_DIR/rclone.conf"
STEP_DELAY="${STEP_DELAY:-1}"

# Colors for output
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m' # No Color

pause() {
    sleep "$STEP_DELAY"
}

usage() {
    echo "Usage: $0 {--collect|--deploy}"
    echo ""
    echo "Options:"
    echo "  --collect   Create a tar archive (rclone-conf.tar) of your rclone config."
    echo "  --deploy    Extract the archive and restore rclone config with correct permissions."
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
        local backup_file="${CONF_FILE}.bak.$(date +%Y%m%d%H%M%S)"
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

    echo -e "${GREEN}Success! Configuration restored.${NC}"
    echo ""
    echo "Next steps:"
    echo "  1. Test live remote connectivity with: rclone lsd drive-crypt:"
    echo -e "  2. ${YELLOW}Once confirmed, remove or move $archive_path to secure storage.${NC}"
}

# Main Logic
if [ $# -ne 1 ]; then
    usage
fi

case "$1" in
    --collect)
        do_collect
        ;;
    --deploy)
        do_deploy
        ;;
    *)
        usage
        ;;
esac
