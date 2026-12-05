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

case "$DB_NAME" in
    ''|*[!a-zA-Z0-9_]*)
        echo "[mariadb] MYSQL_DATABASE may contain only letters, digits, and underscores" >&2
        exit 1
        ;;
esac
case "$DB_USER" in
    ''|*[!a-zA-Z0-9_]*)
        echo "[mariadb] MYSQL_USER may contain only letters, digits, and underscores" >&2
        exit 1
        ;;
esac
[ -n "$ROOT_PASSWORD" ] || { echo "[mariadb] root password secret is empty" >&2; exit 1; }
[ -n "$DB_PASSWORD" ] || { echo "[mariadb] database password secret is empty" >&2; exit 1; }

sql_escape() {
    printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e "s/'/''/g"
}

# Initialize the system database if it does not exist yet.
if [ ! -d "$DATA_DIR/mysql" ]; then
    mariadb-install-db --user=mysql --datadir="$DATA_DIR"
fi

# Apply the database setup on every start so existing volumes also receive the
# remote WordPress account and current grants.
INIT_SQL="$(mktemp)"
trap 'rm -f "$INIT_SQL"' EXIT
ROOT_PASSWORD_SQL="$(sql_escape "$ROOT_PASSWORD")"
DB_PASSWORD_SQL="$(sql_escape "$DB_PASSWORD")"
cat > "$INIT_SQL" <<SQL
ALTER USER 'root'@'localhost' IDENTIFIED BY '${ROOT_PASSWORD_SQL}';
CREATE DATABASE IF NOT EXISTS \`${DB_NAME}\`;
CREATE USER IF NOT EXISTS '${DB_USER}'@'%' IDENTIFIED BY '${DB_PASSWORD_SQL}';
ALTER USER '${DB_USER}'@'%' IDENTIFIED BY '${DB_PASSWORD_SQL}';
GRANT ALL PRIVILEGES ON \`${DB_NAME}\`.* TO '${DB_USER}'@'%';
FLUSH PRIVILEGES;
SQL

# Bootstrap mode executes SQL from stdin without starting a network listener.
mariadbd --user=mysql --datadir="$DATA_DIR" --bootstrap < "$INIT_SQL"

# Replace this shell with the foreground daemon (PID 1).
trap - EXIT
rm -f "$INIT_SQL"
exec mariadbd --user=mysql --datadir="$DATA_DIR"
