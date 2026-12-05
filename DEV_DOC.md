# DEV_DOC.md — Inception (42 project)

Developer-oriented setup and maintenance instructions for the Inception stack.

## Prerequisites

- Linux virtual machine
- Docker Engine + Docker Compose plugin
- GNU Make
- OpenSSL
- Git

Verify:

```sh
docker --version
docker compose version
make --version
openssl version
git --version
```

Ensure the Docker daemon is running and your user can run Docker commands.

## Project layout

```
.
├── Makefile
├── README.md
├── USER_DOC.md
├── DEV_DOC.md
├── .gitignore
├── secrets/                 # local credentials (gitignored)
│   ├── db_root_password.txt
│   ├── db_password.txt
│   └── credentials.txt
└── srcs/
    ├── .env                 # non-sensitive config (gitignored)
    ├── docker-compose.yml   # Compose orchestration
    └── requirements/
        ├── mariadb/
        │   ├── Dockerfile
        │   ├── conf/50-server.cnf
        │   └── tools/init_db.sh
        ├── wordpress/
        │   ├── Dockerfile
        │   ├── conf/www.conf
        │   └── tools/setup_wp.sh
        └── nginx/
            ├── Dockerfile
            ├── conf/nginx.conf
            └── (certificate/key generated at build time)
```

## Base images

Every service builds from the penultimate stable **Debian** release (`debian:12-slim`).
No `latest` tag, no ready-made NGINX / WordPress / MariaDB application images.
Image name matches service name (`nginx`, `wordpress`, `mariadb`).

## Build and start

```sh
# From the repository root (final/)

# One-time VM setup (installs Docker, Make, OpenSSL, Git; creates .env + secrets)
chmod +x first_run.sh
./first_run.sh

# Log out and back in (or run: newgrp docker) so docker group applies

# Edit secrets/*.txt with real passwords before building

make             # build + start (detached); MariaDB creates/updates its DB user and grants
make build       # build the three local images
make up          # start containers
make config      # validate the expanded Compose file
make ps          # service status
make logs        # recent logs
make down        # stop + remove containers/network (keep volumes)
make clean       # same as down
make fclean      # remove containers, images, volumes
make headclean   # full VM reset to pre-first_run state (containers, images, volumes, data, secrets removed)
make re          # full reset and rebuild
```

## Makefile targets

- `setup` — create host data dirs (`/home/mgavorni/data/{db,wordpress}`),
  generate secret files.
- `first_run.sh` — VM setup script (install Docker, Make, OpenSSL, Git,
  create `.env` + `secrets/`, map domain in `/etc/hosts`).
- `build` / `up` / `down` / `clean` / `fclean` / `re` — standard Compose ops.
- `headclean` — full VM reset to pre-`first_run.sh` state (containers, images,
  volumes, data, secrets removed; packages kept).
- `config` / `ps` / `logs` — inspection helpers.
- `eval` — run automated checks derived from eval.txt.
- `git_out` / `git_in` — push/pull project to/from remote repo.

## Configuration

### `srcs/.env`

Non-sensitive values only:

```
DOMAIN_NAME=mgavorni.42.fr
MYSQL_DATABASE=wordpress
MYSQL_USER=wordpress_user
WP_ADMIN_USER=site_owner
WP_USER=site_author
```

### Secrets

Create `secrets/db_root_password.txt`, `secrets/db_password.txt`,
`secrets/credentials.txt` with real passwords (`chmod 600`). They are mounted as
Docker secrets into the containers that need them and are never written into
Dockerfiles or committed files.

### Docker network

A user-defined bridge network ` inception` connects all three services.
WordPress reaches MariaDB at hostname `mariadb`; NGINX reaches php-fpm at
`wordpress:9000`. No `network_mode: host`, no `links`, no `--link`.

### Volumes

Two named volumes with `driver: local` backed by host directories:

- `db_data`      → `/home/mgavorni/data/db`      (mounted at `/var/lib/mysql`)
- `wordpress_data` → `/home/mgavorni/data/wordpress` (mounted at `/var/www/html`)

## Service Dockerfiles

- `srcs/requirements/mariadb/Dockerfile` — MariaDB server + client, config,
  `init_db.sh` entrypoint that applies the database/user grants from secrets on
  every start (including when reusing an existing volume), then runs `mysqld`
  foreground as PID 1.
- `srcs/requirements/wordpress/Dockerfile` — PHP-FPM + WordPress dependencies,
  wp-cli, `setup_wp.sh` entrypoint that waits for MariaDB, installs WordPress,
  creates admin + author users, configures the Home and Posts pages and three
  sample posts, prepares uploads for `www-data`, then runs `php-fpm -F` as PID 1
  with a non-root pool.
- `srcs/requirements/nginx/Dockerfile` — NGINX + OpenSSL, generates a
  self-signed cert for `mgavorni.42.fr`, runs `nginx -g 'daemon off;'` as PID 1.

## Persistence & restarts

All services use `restart: unless-stopped`. Each container runs its real daemon
as PID 1 (mysqld, php-fpm, nginx) — no `tail -f`, `sleep infinity`, or
infinite loops. Data survives container recreation via the named volumes.
`make` rebuilds and recreates services as needed; `make build` no longer removes
volumes. Use `make fclean` only when intentionally deleting persistent data.

## Security checklist

- No passwords/credentials in Dockerfiles or committed files.
- `secrets/` and `srcs/.env` are gitignored.
- Only NGINX publishes ports 80 (HTTP-to-HTTPS redirect) and 443 (HTTPS).
- TLS 1.2 / 1.3 only; older protocols disabled.
- Administrator username `site_owner` contains no `admin`/`administrator`.

## USEFULL
```BASH
docker compose -f srcs/docker-compose.yml up -d --build --force-recreate wordpress
docker compose -f srcs/docker-compose.yml logs --tail=50 wordpress

docker compose -f srcs/docker-compose.yml exec wordpress sh -c 'command -v mariadb'
docker compose -f srcs/docker-compose.yml exec wordpress sh -c 'mariadb -h mariadb -u "$MYSQL_USER" -p"$(cat /run/secrets/db_password)" -e "SELECT 1" "$MYSQL_DATABASE"'
docker compose -f srcs/docker-compose.yml logs --tail=50 mariadb
```