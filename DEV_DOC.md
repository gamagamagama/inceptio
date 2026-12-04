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

Every service builds from the penultimate stable **Alpine** release (`alpine:3.19`).
No `latest` tag, no ready-made NGINX / WordPress / MariaDB application images.
Image name matches service name (`nginx`, `wordpress`, `mariadb`).

## Build and start

```sh
# From the repository root
make             # build + start (detached)
make build       # build the three local images
make up          # start containers
make config      # validate the expanded Compose file
make ps          # service status
make logs        # recent logs
make down        # stop + remove containers/network (keep volumes)
make fclean      # remove containers, images, volumes
make re          # full reset and rebuild
```

## Makefile targets

- `setup` — create host data dirs (`/home/mgavorni/data/{db,wordpress}`),
  generate secret files, and (optionally) generate a local TLS certificate.
- `build` / `up` / `down` / `clean` / `fclean` / `re` — standard Compose ops.
- `config` / `ps` / `logs` — inspection helpers.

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
  `init_db.sh` entrypoint that seeds the DB from secrets then runs `mysqld`
  foreground as PID 1.
- `srcs/requirements/wordpress/Dockerfile` — PHP-FPM + WordPress dependencies,
  wp-cli, `setup_wp.sh` entrypoint that waits for MariaDB, installs WordPress,
  creates admin + author users, then runs `php-fpm -F` as PID 1.
- `srcs/requirements/nginx/Dockerfile` — NGINX + OpenSSL, generates a
  self-signed cert for `mgavorni.42.fr`, runs `nginx -g 'daemon off;'` as PID 1.

## Persistence & restarts

All services use `restart: unless-stopped`. Each container runs its real daemon
as PID 1 (mysqld, php-fpm, nginx) — no `tail -f`, `sleep infinity`, or
infinite loops. Data survives container recreation via the named volumes.

## Security checklist

- No passwords/credentials in Dockerfiles or committed files.
- `secrets/` and `srcs/.env` are gitignored.
- Only NGINX publishes port 443.
- TLS 1.2 / 1.3 only; older protocols disabled.
- Administrator username `site_owner` contains no `admin`/`administrator`.
