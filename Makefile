NAME        := inception
COMPOSE     := docker compose -f srcs/docker-compose.yml
LOGIN       := mgavorni
DOMAIN      := $(LOGIN).42.fr
# Host directory for the database and wordpress bind-mount volumes.
# Override with a different directory, e.g.: make DATA_ROOT=/mnt/data eval
DATA_ROOT   ?= /home/$(LOGIN)/data
export DATA_ROOT
# --- Repository to push/pull the project structure --------------------------
# Edit this URL to point at your own remote repository.
REPO        := git@github.com:mgavorni/inception.git

.PHONY: all setup build up down clean fclean re config ps logs info hosts fix eval git_out git_in

all: build up

# --- Setup: prepare host directories and secrets ----------------------------
# (The TLS certificate is generated at image build time inside the NGINX Dockerfile.)
setup: hosts
	@mkdir -p $(DATA_ROOT)/db $(DATA_ROOT)/wordpress
	@chmod 755 $(DATA_ROOT)/db $(DATA_ROOT)/wordpress
	@mkdir -p secrets
	@if [ ! -f secrets/db_root_password.txt ]; then \
		openssl rand -base64 24 > secrets/db_root_password.txt 2>/dev/null \
		|| printf '%s\n' 'change-me-root-please' > secrets/db_root_password.txt; \
	fi
	@if [ ! -f secrets/db_password.txt ]; then \
		openssl rand -base64 24 > secrets/db_password.txt 2>/dev/null \
		|| printf '%s\n' 'change-me-db-please' > secrets/db_password.txt; \
	fi
	@if [ ! -f secrets/credentials.txt ]; then \
		openssl rand -base64 24 > secrets/credentials.txt 2>/dev/null \
		|| printf '%s\n' 'change-me-wp-please' > secrets/credentials.txt; \
	fi
	@chmod 600 secrets/*.txt
	@echo "[setup] host data dirs: $(DATA_ROOT)/db and $(DATA_ROOT)/wordpress"
	@echo "[setup] secret files created in secrets/ (edit them with real passwords)"
	@echo "[setup] remember: 127.0.0.1 $(DOMAIN)  ->  /etc/hosts"

# --- Hosts file hint (requires sudo) ---------------------------------------
hosts:
	@if ! getent hosts $(DOMAIN) >/dev/null 2>&1; then \
		echo "[hosts] add this line to /etc/hosts (needs sudo):"; \
		echo "        127.0.0.1 $(DOMAIN)"; \
	else \
		echo "[hosts] $(DOMAIN) resolves to $$(getent hosts $(DOMAIN) | awk '{print $$1}')"; \
	fi

# --- Docker Compose targets -------------------------------------------------
build:
	# Remove stale named volumes so they are recreated with the bind-mount
	# driver_opts (host data under /home/mgavorni/data/...).
	-docker volume rm db_data wordpress_data 2>/dev/null || true
	$(COMPOSE) build

up:
	$(COMPOSE) up -d

down:
	$(COMPOSE) down

clean: down

fclean: down
	-docker image rm nginx wordpress mariadb 2>/dev/null || true
	-docker volume rm db_data wordpress_data 2>/dev/null || true

# --- headclean : revert everything first_run.sh did -------------------------
# Stops/removes all containers, images, volumes, networks, host data dirs,
# .env and secrets, and the /etc/hosts entry. Returns the VM to a pre-first_run
# state (except installed packages and docker group membership).
headclean: fclean
	@echo "[headclean] removing all containers..."
	-docker stop $$(docker ps -qa) 2>/dev/null || true
	-docker rm $$(docker ps -qa) 2>/dev/null || true
	@echo "[headclean] removing project images..."
	-docker image rm nginx wordpress mariadb 2>/dev/null || true
	@echo "[headclean] removing project volumes..."
	-docker volume rm db_data wordpress_data 2>/dev/null || true
	@echo "[headclean] removing custom network..."
	-docker network rm inception 2>/dev/null || true
	@echo "[headclean] removing host data dirs under $(DATA_ROOT)..."
	-rm -rf $(DATA_ROOT)/db $(DATA_ROOT)/wordpress 2>/dev/null || true
	-sudo rm -rf $(DATA_ROOT)/db $(DATA_ROOT)/wordpress 2>/dev/null || true
	@echo "[headclean] removing .env and secrets..."
	-rm -f srcs/.env secrets/*.txt 2>/dev/null || true
	-rmdir secrets 2>/dev/null || true
	@echo "[headclean] removing $(DOMAIN) from /etc/hosts..."
	-sudo sed -i "/127.0.0.1 $(DOMAIN)/d" /etc/hosts 2>/dev/null || true
	@echo "[headclean] done. VM state is back to pre-first_run.sh (packages still installed)."

# --- fix : fix stale volumes and restart stack ------------------------------
# Stops all containers, removes stale named volumes, recreates host data dirs,
# regenerates missing .env/secrets, builds images, starts stack, and shows info.
fix:
	@echo "[fix] stopping and removing all containers..."
	-docker stop $$(docker ps -qa) 2>/dev/null || true
	-docker rm   $$(docker ps -qa) 2>/dev/null || true
	@echo "[fix] removing stale named volumes..."
	-docker volume rm db_data wordpress_data 2>/dev/null || true
	@echo "[fix] ensuring host data dirs exist..."
	@mkdir -p $(DATA_ROOT)/db $(DATA_ROOT)/wordpress
	@chmod 755 $(DATA_ROOT)/db $(DATA_ROOT)/wordpress
	@echo "[fix] ensuring .env and secrets exist..."
	@if [ ! -f srcs/.env ]; then \
		printf 'DOMAIN_NAME=%s\nMYSQL_DATABASE=wordpress\nMYSQL_USER=wordpress_user\nWP_ADMIN_USER=site_owner\nWP_USER=site_author\n' "$(DOMAIN)" > srcs/.env; \
		echo "    created srcs/.env"; \
	else \
		echo "    srcs/.env already exists"; \
	fi
	@mkdir -p secrets
	@if [ ! -f secrets/db_root_password.txt ]; then \
		openssl rand -base64 24 > secrets/db_root_password.txt 2>/dev/null \
		|| printf '%s\n' 'change-me-root-please' > secrets/db_root_password.txt; \
	fi
	@if [ ! -f secrets/db_password.txt ]; then \
		openssl rand -base64 24 > secrets/db_password.txt 2>/dev/null \
		|| printf '%s\n' 'change-me-db-please' > secrets/db_password.txt; \
	fi
	@if [ ! -f secrets/credentials.txt ]; then \
		openssl rand -base64 24 > secrets/credentials.txt 2>/dev/null \
		|| printf '%s\n' 'change-me-wp-please' > secrets/credentials.txt; \
	fi
	@chmod 600 secrets/*.txt
	@echo "[fix] building images from local Dockerfiles..."
	$(COMPOSE) build
	@echo "[fix] starting the stack..."
	$(COMPOSE) up -d
	@echo "[fix] stack started. Running info..."
	$(MAKE) info
	@echo ""
	@echo "[fix] done. Test: curl -kI https://$(DOMAIN)"

re: fclean all

config:
	$(COMPOSE) config

ps:
	$(COMPOSE) ps

logs:
	$(COMPOSE) logs --tail=50

# --- info : show diagnostic status of the stack -----------------------------
info:
	@echo "=== Containers ==="
	-$(COMPOSE) ps 2>/dev/null || true
	@echo ""
	@echo "=== Images ==="
	-docker images --format 'table {{.Repository}}\t{{.Tag}}\t{{.ID}}' 2>/dev/null | grep -E 'nginx|wordpress|mariadb|REPOSITORY' || true
	@echo ""
	@echo "=== Volumes ==="
	-docker volume inspect --format '{{ .Name }} -> {{ .Options.device }}' db_data wordpress_data 2>/dev/null || true
	@echo ""
	@echo "=== Networks ==="
	-docker network ls 2>/dev/null | grep inception || true
	@echo ""
	@echo "=== Host data dirs ==="
	-ls -ld $(DATA_ROOT)/db $(DATA_ROOT)/wordpress 2>/dev/null || true

# --- eval : run automated checks derived from eval.txt ----------------------
eval:
	bash tests/eval.sh

# --- git_out : stop services, drop local-only files, commit & push ----------
git_out: down
	@echo "[git_out] stopping services and removing local-only files..."
	-$(COMPOSE) down 2>/dev/null || true
	-docker stop $$(docker ps -qa) 2>/dev/null || true
	-docker rm $$(docker ps -qa) 2>/dev/null || true
	# Remove generated/local-only runtime files (never commit credentials)
	rm -f srcs/.env
	rm -f secrets/*.txt
	rmdir secrets 2>/dev/null || true
	@echo "[git_out] adding and committing project files..."
	git add -A
	git commit -m "$$(date '+%Y-%m-%d %H:%M:%S')" || true
	@echo "[git_out] pushing to $(REPO)..."
	git remote set-url origin $(REPO) 2>/dev/null || git remote add origin $(REPO) 2>/dev/null || true
	git push -u origin HEAD || true
	@echo "[git_out] done. Repository pushed to $(REPO)"

# --- git_in : clone repo, restore .env / secrets, ready to build ------------
git_in:
	@echo "[git_in] cloning from $(REPO)..."
	@if [ -d .git ]; then \
		echo "[git_in] repository already initialized here, pulling instead..."; \
		git pull origin HEAD || true; \
	else \
		git clone $(REPO) . || true; \
	fi
	@echo "[git_in] restoring local-only files..."
	@mkdir -p secrets
	@if [ ! -f srcs/.env ]; then \
		printf 'DOMAIN_NAME=%s\nMYSQL_DATABASE=wordpress\nMYSQL_USER=wordpress_user\nWP_ADMIN_USER=site_owner\nWP_USER=site_author\n' \
			"$(DOMAIN)" > srcs/.env; \
		echo "[git_in] created srcs/.env"; \
	else \
		echo "[git_in] srcs/.env already present"; \
	fi
	@if [ ! -f secrets/db_root_password.txt ]; then \
		printf '%s\n' 'change-me-root-please' > secrets/db_root_password.txt; \
	fi
	@if [ ! -f secrets/db_password.txt ]; then \
		printf '%s\n' 'change-me-db-please' > secrets/db_password.txt; \
	fi
	@if [ ! -f secrets/credentials.txt ]; then \
		printf '%s\n' 'change-me-wp-please' > secrets/credentials.txt; \
	fi
	@chmod 600 secrets/*.txt
	@echo "[git_in] done. Edit secrets/*.txt with real passwords, then run: make setup && make"
