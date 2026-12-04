#!/bin/sh
# MariaDB entrypoint (Debian): initialize the data directory from Docker secrets,
# then run the real mariadbd daemon in the foreground as PID 1.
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

# Start a temporary mariadbd instance in the background for initialization.
mariadbd --user=mysql --datadir="$DATA_DIR" &
MYPID=$!

# Wait until the temporary instance answers to ping.
for i in $(seq 1 30); do
    if mysqladmin ping --silent 2>/dev/null; then
        break
    fi
    sleep 1
done

# Secure root, create the WordPress database and application user.
mysql -u root <<SQL
ALTER USER 'root'@'localhost' IDENTIFIED BY '${ROOT_PASSWORD}';
CREATE DATABASE IF NOT EXISTS ${DB_NAME};
CREATE USER IF NOT EXISTS '${DB_USER}'@'%' IDENTIFIED BY '${DB_PASSWORD}';
GRANT ALL PRIVILEGES ON ${DB_NAME}.* TO '${DB_USER}'@'%';
FLUSH PRIVILEGES;
SQL

# Stop the temporary instance and replace it with the foreground daemon.
mysqladmin -u root -p"${ROOT_PASSWORD}" shutdown >/dev/null 2>&1 || true
wait "$MYPID" 2>/dev/null || true

exec mariadbd --user=mysql --datadir="$DATA_DIR"
