#!/bin/sh
# MariaDB entrypoint (Debian): initialize the data directory from Docker secrets,
# then run the real mariadbd daemon in the foreground as PID 1.
# No background processes and no infinite loops.
set -eu

ROOT_PASSWORD="$(cat /run/secrets/db_root_password)"
DB_PASSWORD="$(cat /run/secrets/db_password)"
DB_USER="${MYSQL_USER:-wordpress_user}"
DB_NAME="${MYSQL_DATABASE:-wordpress}"

DATA_DIR=/var/lib/mysql
mkdir -p /run/mysqld
chown -R mysql:mysql /run/mysqld "$DATA_DIR"

# Initialize the system database if it does not exist yet.
if [ ! -d "$DATA_DIR/mysql" ]; then
    mysql_install_db --user=mysql --datadir="$DATA_DIR" >/dev/null 2>&1 \
    || mariadb-install-db --user=mysql --datadir="$DATA_DIR" >/dev/null 2>&1 || true
fi

# Build an init script that secures root and creates the WordPress DB/user.
INIT_SQL="$(mktemp)"
cat > "$INIT_SQL" <<SQL
ALTER USER 'root'@'localhost' IDENTIFIED BY '${ROOT_PASSWORD}';
CREATE DATABASE IF NOT EXISTS ${DB_NAME};
CREATE USER IF NOT EXISTS '${DB_USER}'@'%' IDENTIFIED BY '${DB_PASSWORD}';
GRANT ALL PRIVILEGES ON ${DB_NAME}.* TO '${DB_USER}'@'%';
FLUSH PRIVILEGES;
SQL

# Run mariadbd in bootstrap mode (foreground, executes init-file then exits).
# This avoids any background process / infinite loop.
mariadbd --user=mysql --datadir="$DATA_DIR" --bootstrap --init-file="$INIT_SQL" >/dev/null 2>&1 || true
rm -f "$INIT_SQL"

# Replace this shell with the foreground daemon (PID 1).
exec mariadbd --user=mysql --datadir="$DATA_DIR"
