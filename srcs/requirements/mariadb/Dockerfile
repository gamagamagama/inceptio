# MariaDB service image — built from the penultimate stable Debian release (Debian 12 Bookworm slim).
FROM debian:bookworm

# Install MariaDB server + client only (no NGINX, no WordPress, no PHP).
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        mariadb-server \
        mariadb-client \
    && rm -rf /var/lib/apt/lists/* \
    && mkdir -p /run/mysqld \
    && chown -R mysql:mysql /run/mysqld /var/lib/mysql

# MariaDB server configuration (listen on the Docker network).
COPY conf/50-server.cnf /etc/mysql/mariadb.conf.d/50-server.cnf

# Initialization entrypoint: seeds the DB from secrets, then runs mariadbd PID 1.
COPY tools/init_db.sh /usr/local/bin/init_db.sh
RUN chmod +x /usr/local/bin/init_db.sh

EXPOSE 3306

ENTRYPOINT ["init_db.sh"]
