#!/usr/bin/env bash
#
# first_run.sh — one-shot setup for the Inception VM.
#
# Installs Docker Engine, Docker Compose, GNU Make, OpenSSL, and Git,
# then configures the host for the Inception stack:
#   - adds your user to the docker group
#   - maps mgavorni.42.fr to 127.0.0.1 in /etc/hosts
#   - creates /home/mgavorni/data/{db,wordpress}
#
# Run as a user with sudo privileges:
#   chmod +x first_run.sh
#   ./first_run.sh
#
# After it finishes, log out and back in (or run: newgrp docker),
# then cd into the project and run: make setup && make

set -euo pipefail

LOGIN="${LOGIN:-mgavorni}"
DOMAIN="${DOMAIN:-mgavorni.42.fr}"
DATA_ROOT="/home/${LOGIN}/data"
PROJECT_DIR="${PROJECT_DIR:-.}"

have() { command -v "$1" >/dev/null 2>&1; }

echo "============================================================="
echo " first_run.sh — Inception VM setup"
echo " Login: $LOGIN  |  Domain: $DOMAIN  |  Project dir: $PROJECT_DIR"
echo "============================================================="

# --------------------------------------------------------------------------
# 0. Become root-capable
# --------------------------------------------------------------------------
if [ "$(id -u)" -ne 0 ] && ! have sudo; then
    echo "ERROR: this script needs sudo or root. Run as a sudoer or as root." >&2
    exit 1
fi

SUDO=""
[ "$(id -u)" -ne 0 ] && SUDO="sudo"

# --------------------------------------------------------------------------
# 1. Install host prerequisites
# --------------------------------------------------------------------------
echo ">>> Updating package indexes and installing prerequisites..."
$SUDO apt-get update
$SUDO apt-get install -y \
    ca-certificates \
    curl \
    gnupg \
    lsb-release \
    git \
    make \
    openssl

# --------------------------------------------------------------------------
# 2. Install Docker Engine + Compose plugin (from Docker's official repo)
# --------------------------------------------------------------------------
if ! have docker; then
    echo ">>> Installing Docker Engine and Compose plugin..."

    # Remove any conflicting old packages
    $SUDO apt-get remove -y \
        docker.io docker-doc docker-compose podman-docker \
        containerd runc 2>/dev/null || true

    # Add Docker's official GPG key
    $SUDO install -m 0755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/debian/gpg \
        | $SUDO gpg --dearmor -o /etc/apt/keyrings/docker.gpg
    $SUDO chmod a+r /etc/apt/keyrings/docker.gpg

    # Add the repository for the current Debian release
    . /etc/os-release
    echo \
        "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
        https://download.docker.com/linux/debian \
        $VERSION_CODENAME stable" \
        | $SUDO tee /etc/apt/sources.list.d/docker.list > /dev/null

    $SUDO apt-get update
    $SUDO apt-get install -y \
        docker-ce \
        docker-ce-cli \
        containerd.io \
        docker-buildx-plugin \
        docker-compose-plugin
else
    echo ">>> Docker is already installed — skipping."
fi

# --------------------------------------------------------------------------
# 3. Let the current user run docker without sudo
# --------------------------------------------------------------------------
echo ">>> Adding user '$USER' to the docker group..."
$SUDO usermod -aG docker "$USER"

# --------------------------------------------------------------------------
# 4. Map the project domain to the local VM
# --------------------------------------------------------------------------
echo ">>> Mapping $DOMAIN -> 127.0.0.1 in /etc/hosts..."
if ! getent hosts "$DOMAIN" >/dev/null 2>&1; then
    $SUDO sh -c "printf '%s\n' '127.0.0.1 $DOMAIN' >> /etc/hosts"
    echo "    added: 127.0.0.1 $DOMAIN"
else
    echo "    $DOMAIN already resolves to $(getent hosts "$DOMAIN" | awk '{print $1}')"
fi

# --------------------------------------------------------------------------
# 5. Create persistent host data directories
# --------------------------------------------------------------------------
echo ">>> Creating host data directories under $DATA_ROOT..."
$SUDO mkdir -p "$DATA_ROOT/db" "$DATA_ROOT/wordpress"
$SUDO chown -R "$USER":"$USER" "$DATA_ROOT"
$SUDO chmod 755 "$DATA_ROOT/db" "$DATA_ROOT/wordpress"
echo "    $DATA_ROOT/db"
echo "    $DATA_ROOT/wordpress"

# --------------------------------------------------------------------------
# 6. Create .env and secrets files in the project directory
# --------------------------------------------------------------------------
echo ">>> Creating .env and secrets in $PROJECT_DIR..."

# Non-sensitive configuration (tracked-safe, but still gitignored)
if [ ! -f "$PROJECT_DIR/srcs/.env" ]; then
    cat > "$PROJECT_DIR/srcs/.env" <<EOF
DOMAIN_NAME=$DOMAIN
MYSQL_DATABASE=wordpress
MYSQL_USER=wordpress_user
WP_ADMIN_USER=site_owner
WP_USER=site_author
EOF
    echo "    created $PROJECT_DIR/srcs/.env"
else
    echo "    $PROJECT_DIR/srcs/.env already exists — skipping"
fi

# Sensitive credentials (gitignored — never commit these)
mkdir -p "$PROJECT_DIR/secrets"
generate_secret() {
    local file="$1"
    local fallback="$2"
    if [ ! -f "$file" ]; then
        if openssl rand -base64 24 > "$file" 2>/dev/null; then
            echo "    created $file (random password)"
        else
            printf '%s\n' "$fallback" > "$file"
            echo "    created $file (fallback: $fallback)"
        fi
        chmod 600 "$file"
    else
        echo "    $file already exists — skipping"
    fi
}
generate_secret "$PROJECT_DIR/secrets/db_root_password.txt" 'change-me-root-please'
generate_secret "$PROJECT_DIR/secrets/db_password.txt"       'change-me-db-please'
generate_secret "$PROJECT_DIR/secrets/credentials.txt"       'change-me-wp-please'

echo "    IMPORTANT: edit $PROJECT_DIR/secrets/*.txt with real passwords before building"

# --------------------------------------------------------------------------
# 7. Verify
# --------------------------------------------------------------------------
echo ""
echo "============================================================="
echo " Verification"
echo "============================================================="
docker --version
docker compose version
make --version | head -1
openssl version | head -1
git --version | head -1
getent hosts "$DOMAIN"

echo ""
echo "============================================================="
echo " DONE — important next steps"
echo "============================================================="
echo " 1. Log out and back in (or run: newgrp docker) so docker group"
echo "    membership takes effect."
echo " 2. cd into the Inception project folder."
echo " 3. Edit secrets/*.txt with real passwords (they were created with"
echo "    fallback defaults — replace them before going live)."
echo " 4. Run: make setup && make"
echo " 5. Open: https://$DOMAIN  (accept the self-signed cert warning)"
echo "============================================================="
