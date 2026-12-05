# USER_DOC.md — Inception (42 project)

End-user / administrator guide for the Inception web infrastructure.

## What this project is

Inception is a small web stack running with Docker Compose inside a virtual machine:

- **NGINX** — the only public entry point. Redirects HTTP on port 80 to HTTPS and serves HTTPS on port 443 (TLS 1.2 / 1.3 only).
- **WordPress + php-fpm** — the website and administration panel, no NGINX inside.
- **MariaDB** — the WordPress database, no NGINX inside.

The three services run in separate containers on a custom Docker network. NGINX is the only service exposed to the host (ports 80 and 443). WordPress and MariaDB are reachable only through the Docker network.

## Prerequisites (host / VM)

- A Linux virtual machine with Docker Engine, Docker Compose, GNU Make, and OpenSSL.
- The current user must be able to run Docker commands.
- The domain `mgavorni.42.fr` must resolve to the VM. Add this to `/etc/hosts`:

```
127.0.0.1 mgavorni.42.fr
```

## Start / stop the stack

Run all commands from the repository root (`final/`):

```sh
# One-time VM setup (install Docker, Make, OpenSSL, Git, create .env + secrets)
chmod +x first_run.sh
./first_run.sh

# Log out and back in (or run: newgrp docker) so docker group applies

# Edit secrets/*.txt with real passwords before building

# Build all images and start the stack (make now builds automatically)
make

# Build images only
make build

# Start containers (detached)
make up

# Stop containers and remove the Compose network (volumes are kept)
make down

# Same as down
make clean

# Stop, remove containers, images, and project volumes (DELETES persistent data)
make fclean

# Full reset: fclean then build and start
make re

# Return VM to pre-first_run state (containers, images, volumes, data, secrets removed)
make headclean

# Show container status
make ps

# Show recent logs
make logs
```

## Access the website

Open in a browser:

```
https://mgavorni.42.fr
```

A browser warning is expected because the certificate is locally generated (self-signed). Accept it for local testing.

WordPress administration panel:

```
https://mgavorni.42.fr/wp-admin
```

HTTP requests to `http://mgavorni.42.fr` are redirected to HTTPS. The HTTPS
endpoint still uses the configured certificate, so browsers may warn if it is
self-signed or does not match the hostname.

## Credentials

- Sensitive values (database root password, database user password, WordPress
  password) live in local files under `secrets/` and are supplied to the
  containers as Docker secrets. They are **not** committed to Git.
- Non-sensitive configuration lives in `srcs/.env` (domain, database name,
  database user, WordPress usernames).

`first_run.sh` creates both `srcs/.env` and `secrets/{db_root_password,db_password,credentials}.txt`
with default values. Edit `secrets/*.txt` with real passwords before building:

```sh
chmod 600 secrets/*.txt
```

Example `srcs/.env`:

```
DOMAIN_NAME=mgavorni.42.fr
MYSQL_DATABASE=wordpress
MYSQL_USER=wordpress_user
WP_ADMIN_USER=site_owner
WP_USER=site_author
```

The WordPress administrator username is `site_owner` (it must not contain
`admin` or `administrator`).

## Data persistence

Two Docker named volumes store persistent data:

- `db_data` — MariaDB database files (`/home/mgavorni/data/db` on the host).
- `wordpress_data` — WordPress files (`/home/mgavorni/data/wordpress` on the host).

`docker compose down` / `make down` preserves these volumes, so the site and
database survive container recreation. `make fclean` removes them.

On each MariaDB start, its entrypoint applies the database user and grants from
`srcs/.env` and `secrets/db_password.txt`, including for an existing data
volume. Running `make` rebuilds and starts the stack with that setup; it does
not remove persistent data. Use `make fclean` only when you intend to delete it.

The Compose volume paths default to `/home/mgavorni/data` when `DATA_ROOT` is
not set. To use a different host directory, export `DATA_ROOT` before running
Compose or pass it to Make, for example `make DATA_ROOT=/mnt/data up`.

Compose commands use service keys, not container names: use `wordpress` (not
`inception-wordpress`) with commands such as `docker compose exec` and
`docker compose logs`.

## Basic checks

```sh
# Containers should be running
make ps

# Only NGINX should publish ports 80 and 443
docker ps

# Test the HTTPS endpoint (accept self-signed cert with -k)
curl -kI https://mgavorni.42.fr

# Recent logs per service
make logs
```
