*This project has been created as part of the 42 curriculum by mgavorni.*

# Description
Inception builds a small web infrastructure with Docker Compose inside a virtual machine. The mandatory stack contains three dedicated services:

- NGINX, the only public entry point, redirecting HTTP port 80 to HTTPS and serving HTTPS on port 443 with TLS 1.2 or TLS 1.3 only.
- WordPress with php-fpm, without NGINX, for the website and administration panel.
- MariaDB, without NGINX, for the WordPress database.

Each service has its own image and Dockerfile. The images are built locally from the penultimate stable Alpine or Debian release; ready-made application images and the `latest` tag are not used. The services communicate through a dedicated Docker network and restart after a crash.

# Instructions
## Prerequisites
1. Use a Linux virtual machine with Docker Engine, Docker Compose, GNU Make, and OpenSSL installed.
2. Clone this repository and work from its root directory.
3. Replace every `login` placeholder with the 42 login used for the project. The required domain is `login.42.fr`.
4. Add the domain to the VM hosts file so it resolves to the local address:

```text
127.0.0.1 login.42.fr
```

## Configure the project
1. Create `srcs/.env` for non-sensitive values such as `DOMAIN_NAME`, database name, database user, and WordPress administrator and user names.
2. Create the `secrets/` files required by Compose for the database root password, database user password, and WordPress credentials. Keep these files local and out of version control.
3. Ensure the Compose file declares two Docker named volumes: one for the MariaDB database and one for the WordPress files. Their host-side data must be stored below `/home/login/data`.
4. Ensure the Compose file declares a custom network and attaches all mandatory services to it. Do not use `network: host`, `links`, or `--link`.
5. Check that no Dockerfile contains a password or other credential. Credentials must be supplied through environment variables or Docker secrets.

## Build and start
Run the project through the root Makefile. A typical Makefile should provide the following targets:

```sh
make              # Build images and start the stack
make build        # Build the locally defined images
make up           # Start containers in detached mode
make down         # Stop and remove containers and the Compose network
make clean        # Stop the stack without deleting named volumes
make fclean       # Remove containers, images, and project volumes
make re           # Rebuild the project from a clean state
```

The Makefile must call Docker Compose with `srcs/docker-compose.yml`; Docker Compose must call one Dockerfile per service. Do not start a container with an infinite loop such as `tail -f`, `sleep infinity`, `bash`, or `while true`. Each container must run its actual foreground daemon as PID 1.

## Access and verify
1. Open `https://login.42.fr` in a browser. A browser warning is expected when the certificate is locally generated.
2. Open `https://login.42.fr/wp-admin` for the WordPress administration panel.
3. Check the service state:

```sh
docker compose -f srcs/docker-compose.yml ps
docker compose -f srcs/docker-compose.yml logs --tail=50 nginx
docker compose -f srcs/docker-compose.yml logs --tail=50 wordpress
docker compose -f srcs/docker-compose.yml logs --tail=50 mariadb
```

4. Confirm that only NGINX publishes ports 80 and 443. WordPress and MariaDB must be reachable only through the Docker network.
5. Confirm persistence by stopping and recreating the containers, then checking that the WordPress site and database still exist.

## Credentials and data
Passwords belong in local Docker secret files and must never be committed. Non-sensitive configuration belongs in `srcs/.env`, which should also be excluded from version control when it contains private values. The two named volumes preserve database data and WordPress files under `/home/login/data`; removing those volumes deletes the persistent project data.

# Project description
Docker Compose orchestrates the infrastructure while keeping each process in a dedicated container. The source tree contains the root Makefile, `srcs/docker-compose.yml`, the Compose `.env` file, one Dockerfile and configuration directory per service, and local `secrets/` files. The mandatory design deliberately keeps NGINX, WordPress/php-fpm, and MariaDB separate so each service can be built, restarted, inspected, and secured independently.

**Virtual Machines vs Docker**
Virtual machines emulate complete computers and run a separate guest operating system, which gives strong isolation but uses more memory and storage. Docker containers isolate processes while sharing the VM kernel, so they start faster and use fewer resources. This project still runs inside a VM because the subject requires it, and uses Docker inside that VM for the services.

**Secrets vs Environment Variables**
Environment variables are appropriate for non-sensitive settings such as a domain name and service names, but can be exposed through configuration and container inspection. Docker secrets expose passwords only to the services that need them and avoid putting credentials in Dockerfiles or committed Compose files. This project uses both mechanisms for their appropriate purposes.

**Docker Network vs Host Network**
A user-defined Docker network gives containers private service-to-service DNS and network isolation. Host networking removes that isolation and makes a container share the host network stack. This project uses a declared Docker network and publishes only NGINX ports 80 and 443.

**Docker Volumes vs Bind Mounts**
Named volumes are managed by Docker and survive container replacement. Bind mounts directly map arbitrary host paths into containers and couple the stack to the host filesystem. This project uses named volumes, not bind mounts, for both required persistent stores, with Docker configured to place their data under `/home/login/data`.

# Resources
- Docker documentation: https://docs.docker.com/
- Docker Compose documentation: https://docs.docker.com/compose/
- Docker volumes: https://docs.docker.com/engine/storage/volumes/
- NGINX documentation: https://nginx.org/en/docs/
- WordPress documentation: https://wordpress.org/documentation/
- MariaDB documentation: https://mariadb.com/kb/en/documentation/
- OpenSSL documentation: https://www.openssl.org/docs/

## AI usage
AI was used to interpret the Inception subject, organize the README requirements, explain the Docker design comparisons, and draft the step-by-step documentation. AI did not replace testing or the verification of the local Compose files, secrets, certificates, and service behavior.
