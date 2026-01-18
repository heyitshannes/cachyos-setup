#!/bin/bash

# ==============================================================================
# CachyOS Automated Provisioning & Restoration Script
# v7 - Robust Syntax Edition
# ==============================================================================

# --- Configuration: Software Lists ---

# Official CachyOS/Arch Repository Packages
OFFICIAL_PKGS=(
    "git"
    "base-devel"
    "discord"
    "transmission-qt"
    "libreoffice-fresh"
    "cachyos-gaming-meta"
    "cachyos-gaming-applications"
    "htop"
    "btop"
    "stow"
    "fish"
    "zsh"
    "cachyos-zsh-config"
    "apparmor"
    "ufw"
)

# AUR Packages (Installed via paru)
AUR_PKGS=(
    "docker-desktop"
    "spotify"
    "visual-studio-code-bin"
    "proton-cachyos"
    "nosqlbooster-mongodb"
    "postman-bin"
    "gitkraken"
    "helium-browser-bin"
    "teams-for-linux"
    "protonup-qt"
    "slack-desktop"
)

# --- Helper Functions ---

log() {
    echo -e "\033[0;34m[INFO]\033[0m $*"
}

success() {
    echo -e "\033[0;32m[SUCCESS]\033[0m $*"
}

error() {
    echo -e "\033[0;31m[ERROR]\033[0m $*"
}

# ------------------------------------------------------------------------------
# PHASE 1: PRE-FLIGHT CHECKS
# ------------------------------------------------------------------------------

# [Check 1] Ensure script is NOT run as root
if test "$(id -u)" -eq 0; then
    error "Please do NOT run this script as root (do not use sudo)."
    exit 1
fi

# [Check 2] Internet Connectivity
log "Verifying internet connection..."
if ! ping -c 1 archlinux.org > /dev/null 2>&1; then
    error "No internet connection detected. Please connect and retry."
    exit 1
fi

# ------------------------------------------------------------------------------
# PHASE 2: PRIVILEGE MANAGEMENT
# ------------------------------------------------------------------------------

log "Acquiring sudo privilege..."
sudo -v

# Keep-alive loop
# Updates sudo timestamp every 60 seconds until script finishes
( while true; do sudo -n true; sleep 60; done ) 2>/dev/null &
SUDO_PID=$!
# Kill the loop when the script exits
trap "kill $SUDO_PID 2>/dev/null" EXIT

# ------------------------------------------------------------------------------
# PHASE 3: ENVIRONMENT STABILIZATION
# ------------------------------------------------------------------------------

log "Stabilizing build environment..."

# 1. Fix Stale Lock Files
if test -f /var/lib/pacman/db.lck; then
    log "Removing stale pacman lock file..."
    sudo rm /var/lib/pacman/db.lck
fi

# 2. Optimize Mirrors
if command -v cachyos-rate-mirrors > /dev/null 2>&1; then
    log "Ranking mirrors..."
    sudo cachyos-rate-mirrors --save=/etc/pacman.d/cachyos-mirrorlist
else
    log "cachyos-rate-mirrors not found, skipping..."
fi

# 3. Refresh Keyrings
log "Refreshing PGP Keyrings..."
sudo pacman-key --init
sudo pacman-key --populate archlinux cachyos
sudo pacman-key --refresh-keys || echo "Warning: Keyserver refresh timed out."
sudo pacman -Sy --noconfirm archlinux-keyring cachyos-keyring

# ------------------------------------------------------------------------------
# PHASE 4: SYSTEM UPDATE & PREREQUISITES
# ------------------------------------------------------------------------------

log "Performing full system update..."
sudo pacman -Syu --noconfirm

log "Installing build prerequisites..."
sudo pacman -S --needed --noconfirm base-devel git

# ------------------------------------------------------------------------------
# PHASE 5: PACKAGE INSTALLATION
# ------------------------------------------------------------------------------

install_repo_pkgs() {
    log "Installing Official Packages..."
    local list="${OFFICIAL_PKGS[*]}"
    if sudo pacman -S --needed --noconfirm $list; then
        success "Official packages installed."
    else
        error "Some official packages failed to install."
    fi
}

install_aur_pkgs() {
    log "Installing AUR/Paru Packages..."
    local list="${AUR_PKGS[*]}"
    if paru -S --needed --noconfirm --skipreview $list; then
        success "AUR packages installed."
    else
        error "Some AUR packages failed to install."
    fi
}

# Install Official Packages
if test -n "${OFFICIAL_PKGS[*]}"; then
    install_repo_pkgs
else
    log "No official packages defined."
fi

# Install AUR Packages
if test -n "${AUR_PKGS[*]}"; then
    install_aur_pkgs
else
    log "No AUR packages defined."
fi

# ------------------------------------------------------------------------------
# PHASE 6: CONFIGURATION
# ------------------------------------------------------------------------------

log "Applying configurations..."

# --- Docker Configuration ---
if command -v docker > /dev/null 2>&1; then
    log "Configuring Docker..."
    sudo systemctl enable docker.service
    sudo systemctl start docker.service

    # Add user to docker group
    if ! groups "$USER" | grep -q "docker"; then
        log "Adding user $USER to docker group..."
        sudo usermod -aG docker "$USER"
    fi
fi

# --- ZSH Configuration ---
if command -v zsh > /dev/null 2>&1; then
    log "Configuring ZSH..."

    # 1. Change Default Shell
    CURRENT_SHELL=$(grep "^$USER:" /etc/passwd | cut -d: -f7)

    case "$CURRENT_SHELL" in
        */zsh)
            log "Default shell is already ZSH."
            ;;
        *)
            log "Changing default shell to ZSH..."
            sudo chsh -s /usr/bin/zsh "$USER"
            success "Default shell set to ZSH (requires logout)."
            ;;
    esac

    # 2. Apply CachyOS ZSH Config
    CACHY_CONFIG="/usr/share/cachyos-zsh-config/zshrc"
    USER_CONFIG="$HOME/.zshrc"

    if test ! -f "$USER_CONFIG"; then
        log "Applying CachyOS ZSH template..."
        if test -f "$CACHY_CONFIG"; then
            cp "$CACHY_CONFIG" "$USER_CONFIG"
            success "CachyOS ZSH config installed."
        elif test -f /etc/skel/.zshrc; then
            cp /etc/skel/.zshrc "$USER_CONFIG"
            success "Copied default ZSH config."
        else
            error "Could not find ZSH template."
        fi
    fi
fi

# --- Security & Firewall ---
if systemctl list-unit-files | grep -q apparmor.service; then
    log "Enabling AppArmor..."
    sudo systemctl enable --now apparmor.service
fi

if command -v ufw > /dev/null 2>&1; then
    log "Enabling UFW..."
    sudo ufw enable
    sudo systemctl enable ufw
fi

# ------------------------------------------------------------------------------
# PHASE 7: CLEANUP & FINISH
# ------------------------------------------------------------------------------

log "Cleaning up package cache..."
# Remove orphans
sudo pacman -Rns --noconfirm $(pacman -Qdtq) 2>/dev/null || true
# Clean cache
paru -Scc --noconfirm

echo ""
echo "================================================================"
success "CachyOS Automated Setup Complete!"
echo "================================================================"
echo "1. Reboot your system."
echo "2. Log out/in if you changed your shell."
echo "================================================================"

exit 0
