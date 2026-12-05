#!/bin/sh
# MariaDB entrypoint (Debian): initialize/update the database from Docker
# secrets, then run the real mariadbd daemon in the foreground as PID 1.
set -eu
umask 077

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
INIT_SOCKET=/run/mysqld/init.sock
INIT_PID_FILE=/run/mysqld/init.pid
TEMP_PID=
cleanup() {
    if [ -n "$TEMP_PID" ]; then
        kill -TERM "$TEMP_PID" 2>/dev/null || true
        wait "$TEMP_PID" 2>/dev/null || true
    fi
    rm -f "$INIT_SQL" "$INIT_SOCKET" "$INIT_PID_FILE"
}
trap cleanup EXIT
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

# Start temporarily with grant tables enabled but without a TCP listener. This
# lets the setup SQL update users and grants on both new and existing volumes.
mariadbd --user=mysql --datadir="$DATA_DIR" \
    --skip-networking --socket="$INIT_SOCKET" --pid-file="$INIT_PID_FILE" &
TEMP_PID=$!

for i in $(seq 1 60); do
    if mariadb-admin --no-defaults --protocol=socket \
        --socket="$INIT_SOCKET" ping --silent >/dev/null 2>&1; then
        break
    fi
    if [ "$i" -eq 60 ]; then
        echo "[mariadb] temporary server did not become ready" >&2
        exit 1
    fi
    sleep 1
done

mariadb_socket() {
    mariadb --no-defaults --protocol=socket --socket="$INIT_SOCKET" -uroot "$@"
}

if mariadb_socket -e 'SELECT 1' >/dev/null 2>&1; then
    mariadb_socket < "$INIT_SQL"
else
    MYSQL_PWD="$ROOT_PASSWORD" mariadb_socket < "$INIT_SQL"
fi

MYSQL_PWD="$ROOT_PASSWORD" mariadb-admin --no-defaults --protocol=socket \
    --socket="$INIT_SOCKET" -uroot shutdown
wait "$TEMP_PID"
TEMP_PID=
rm -f "$INIT_SQL" "$INIT_SOCKET" "$INIT_PID_FILE"
trap - EXIT

# Run the application server in the foreground as PID 1.
exec mariadbd --user=mysql --datadir="$DATA_DIR"
