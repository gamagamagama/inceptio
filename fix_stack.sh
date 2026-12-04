#!/usr/bin/env bash
#
# fix_stack.sh — one-shot script to fix volume mount points and
# (re)build/start the Inception stack from local Dockerfiles.
#
# What it does:
#   1. Stops and removes all containers
#   2. Removes stale named volumes (db_data, wordpress_data)
#   3. Creates host data dirs under /home/mgavorni/data/{db,wordpress}
#   4. Ensures srcs/.env and secrets/*.txt exist (create if missing)
#   5. Builds all three images locally from debian:12-slim + apt-get
#   6. Starts the stack with docker compose up -d
#   7. Verifies volume mount points are under /home/mgavorni/data/
#
# Run from the final/ directory:
#   chmod +x fix_stack.sh
#   ./fix_stack.sh
#

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COMPOSE="docker compose -f srcs/docker-compose.yml"
LOGIN="${LOGIN:-mgavorni}"
DOMAIN="${DOMAIN:-mgavorni.42.fr}"
DATA_ROOT="/home/${LOGIN}/data"

echo "============================================================="
echo " fix_stack.sh — repair volume mounts and (re)start stack"
echo " Project dir: $PROJECT_DIR"
echo " Data root:   $DATA_ROOT"
echo "============================================================="

# --------------------------------------------------------------------------
# 0. Sanity checks
# --------------------------------------------------------------------------
if ! docker info >/dev/null 2>&1; then
    echo "ERROR: Docker daemon is not reachable."
    echo "       Start it with: sudo systemctl start docker"
    echo "       (and add your user to the docker group, then log out/in)"
    exit 1
fi

if [ ! -f "$PROJECT_DIR/srcs/docker-compose.yml" ]; then
    echo "ERROR: $PROJECT_DIR/srcs/docker-compose.yml not found."
    echo "       Run this script from the final/ directory."
    exit 1
fi

# --------------------------------------------------------------------------
# 1. Stop and remove all containers
# --------------------------------------------------------------------------
echo ""
echo ">>> Step 1: stopping and removing all containers..."
docker stop $(docker ps -qa) 2>/dev/null || true
docker rm   $(docker ps -qa) 2>/dev/null || true
echo "    containers cleaned."

# --------------------------------------------------------------------------
# 2. Remove stale named volumes so they get recreated with bind mounts
# --------------------------------------------------------------------------
echo ""
echo ">>> Step 2: removing stale named volumes..."
docker volume rm db_data wordpress_data 2>/dev/null || true
echo "    volumes removed (db_data, wordpress_data)."

# --------------------------------------------------------------------------
# 3. Create host data directories
# --------------------------------------------------------------------------
echo ""
echo ">>> Step 3: creating host data directories..."
mkdir -p "$DATA_ROOT/db" "$DATA_ROOT/wordpress"
chmod 755 "$DATA_ROOT/db" "$DATA_ROOT/wordpress"
echo "    created $DATA_ROOT/db"
echo "    created $DATA_ROOT/wordpress"

# --------------------------------------------------------------------------
# 4. Ensure .env and secrets exist
# --------------------------------------------------------------------------
echo ""
echo ">>> Step 4: ensuring .env and secrets exist..."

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
chmod 600 "$PROJECT_DIR/secrets"/*.txt 2>/dev/null || true

# --------------------------------------------------------------------------
# 5. Build all images locally (removes stale volumes before build)
# --------------------------------------------------------------------------
echo ""
echo ">>> Step 5: building images from local Dockerfiles..."
docker volume rm db_data wordpress_data 2>/dev/null || true
"$COMPOSE" build

# --------------------------------------------------------------------------
# 6. Start the stack
# --------------------------------------------------------------------------
echo ""
echo ">>> Step 6: starting the stack..."
"$COMPOSE" up -d

echo ""
echo ">>> Waiting a few seconds for services to come up..."
sleep 5

# --------------------------------------------------------------------------
# 7. Verify volume mount points
# --------------------------------------------------------------------------
echo ""
echo ">>> Step 7: verifying volume mount points..."
echo ""
docker volume inspect --format '  {{ .Name }} -> {{ .Mountpoint }}' db_data wordpress_data 2>/dev/null || true

echo ""
echo "============================================================="
echo " fix_stack.sh — done"
echo "============================================================="
echo ""
echo "Next steps:"
echo "  1. Check mount points show /home/mgavorni/data/db and /home/mgavorni/data/wordpress"
echo "  2. Test: curl -kI https://$DOMAIN"
echo "  3. Open: https://$DOMAIN   (accept self-signed cert warning)"
echo "  4. Run: make eval            (automated checks)"
echo ""
echo "If mount points are still wrong, run again: ./fix_stack.sh"
echo "============================================================="
