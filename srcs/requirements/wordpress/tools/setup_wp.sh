#!/bin/sh
# WordPress entrypoint (Debian): wait for MariaDB, install/configure WordPress from
# Docker secrets, then run php-fpm in the foreground as PID 1.
set -eu

DB_HOST="${WORDPRESS_DB_HOST:-mariadb}"
DB_NAME="${WORDPRESS_DB_NAME:-wordpress}"
DB_USER="${WORDPRESS_DB_USER:-wordpress_user}"
DB_PASSWORD="$(cat /run/secrets/db_password)"
WP_ADMIN_USER="${WP_ADMIN_USER:-site_owner}"
WP_ADMIN_PASSWORD="$(cat /run/secrets/credentials)"
WP_USER="${WP_USER:-site_author}"
WP_USER_PASSWORD="$(cat /run/secrets/credentials)"
WP_DOMAIN="${DOMAIN_NAME:-mgavorni.42.fr}"
WP_URL="https://${WP_DOMAIN}"
WP_TITLE="Inception"
WP_DIR=/var/www/html
PHP_VER=8.2

# --- Wait for MariaDB to become reachable ----------------------------------
for i in $(seq 1 60); do
    if mariadb -h "${DB_HOST}" -u "${DB_USER}" -p"${DB_PASSWORD}" -e "SELECT 1" >/dev/null 2>&1; then
        break
    fi
    echo "[wordpress] waiting for mariadb ($i)..."
    sleep 2
done

# --- Download WordPress core if not already present ------------------------
if [ ! -f "${WP_DIR}/wp-settings.php" ]; then
    rm -rf "${WP_DIR:?}"/*
    curl -fsSL -o /tmp/wordpress.tar.gz https://wordpress.org/latest.tar.gz
    tar xzf /tmp/wordpress.tar.gz -C /tmp
    cp -a /tmp/wordpress/. "${WP_DIR}/"
    rm -rf /tmp/wordpress /tmp/wordpress.tar.gz
    chown -R root:root "${WP_DIR}"
fi

# --- Generate wp-config.php from secrets -----------------------------------
cat > "${WP_DIR}/wp-config.php" <<'PHP'
<?php
define( 'DB_NAME', 'DB_NAME_PLACEHOLDER' );
define( 'DB_USER', 'DB_USER_PLACEHOLDER' );
define( 'DB_PASSWORD', 'DB_PASSWORD_PLACEHOLDER' );
define( 'DB_HOST', 'DB_HOST_PLACEHOLDER' );
define( 'DB_CHARSET', 'utf8mb4' );
define( 'DB_COLLATE', '' );
$table_prefix = 'wp_';
define( 'WP_DEBUG', false );
if ( ! defined( 'ABSPATH' ) ) {
    define( 'ABSPATH', '/var/www/html/' );
}
require_once ABSPATH . 'wp-settings.php';
PHP

sed -i "s#DB_NAME_PLACEHOLDER#${DB_NAME}#g" "${WP_DIR}/wp-config.php"
sed -i "s#DB_USER_PLACEHOLDER#${DB_USER}#g" "${WP_DIR}/wp-config.php"
sed -i "s#DB_PASSWORD_PLACEHOLDER#${DB_PASSWORD}#g" "${WP_DIR}/wp-config.php"
sed -i "s#DB_HOST_PLACEHOLDER#${DB_HOST}#g" "${WP_DIR}/wp-config.php"
chown root:www-data "${WP_DIR}/wp-config.php"
chmod 640 "${WP_DIR}/wp-config.php"

# --- Install WordPress (create tables) via wp-cli --------------------------
cd "${WP_DIR}"
if ! wp core is-installed --allow-root 2>/dev/null; then
    wp core install \
        --url="${WP_URL}" \
        --title="${WP_TITLE}" \
        --admin_user="${WP_ADMIN_USER}" \
        --admin_password="${WP_ADMIN_PASSWORD}" \
        --admin_email="webmaster@${WP_DOMAIN}" \
        --skip-email \
        --allow-root
fi

# --- Create the second (non-admin) WordPress user --------------------------
if ! wp user get "${WP_USER}" --allow-root >/dev/null 2>&1; then
    wp user create "${WP_USER}" "user@${WP_DOMAIN}" \
        --role=author \
        --user_pass="${WP_USER_PASSWORD}" \
        --allow-root
fi

# --- Ensure the site URL uses HTTPS ----------------------------------------
wp option update home "${WP_URL}" --allow-root >/dev/null 2>&1 || true
wp option update siteurl "${WP_URL}" --allow-root >/dev/null 2>&1 || true

# PHP-FPM runs as www-data; grant it access to WordPress's writable uploads.
mkdir -p "${WP_DIR}/wp-content/uploads"
chown -R www-data:www-data "${WP_DIR}/wp-content/uploads"

# --- Run php-fpm as the real foreground daemon (PID 1) ---------------------
exec php-fpm${PHP_VER} -F
