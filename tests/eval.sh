#!/usr/bin/env bash
#
# eval.sh — automated checks derived from eval.txt for the Inception project.
#
# Runs the scriptable preliminary + mandatory checks. A few eval points are
# inherently interactive (defense, browser access, VM reboot) and are reported
# as INFO / manual reminders rather than automated PASS/FAIL.
#
# Usage: bash tests/eval.sh   (or: make eval)

set -u

COMPOSE="docker compose -f srcs/docker-compose.yml"
DOMAIN="${DOMAIN:-mgavorni.42.fr}"
LOGIN="${LOGIN:-mgavorni}"
DATA_ROOT="${DATA_ROOT:-/home/${LOGIN}/data}"

PASS=0
FAIL=0
INFO=0

ok()   { echo "[PASS] $1"; PASS=$((PASS + 1)); }
fail() { echo "[FAIL] $1"; FAIL=$((FAIL + 1)); }
info() { echo "[INFO] $1"; INFO=$((INFO + 1)); }

echo "============================================================"
echo " Inception automated eval (from eval.txt)"
echo " Domain: $DOMAIN  |  Login: $LOGIN  |  Data root: $DATA_ROOT"
echo "============================================================"

# --------------------------------------------------------------------------
# Preliminary checks
# --------------------------------------------------------------------------
echo ""
echo "--- Preliminary checks ---"

# 1. No credentials / secrets in tracked files outside secrets/
# Flag actual hardcoded credential values (keyword = literal value), not mere
# mentions of the words "password"/"secret" in documentation or Compose files.
CRED_PATTERN='(password|secret|api_key|token)\s*[:=]\s*['"'"']?[^'"'"' ${]{4,}['"'"']?'
if git grep -n -I -Ei "$CRED_PATTERN" -- ':!secrets/*' 2>/dev/null | grep -q .; then
    fail "Credentials found in tracked files outside secrets/ (eval stops at 0)"
else
    ok "No credentials committed outside secrets/"
fi

# 2. docker-compose.yml: no 'network: host' / network_mode: host / links
if grep -Ei 'network:\s*host|network_mode:\s*host|^\s*links:' srcs/docker-compose.yml >/dev/null 2>&1; then
    fail "docker-compose.yml uses host network or links (eval ends now)"
else
    ok "docker-compose.yml has no host network / links"
fi

# 3. docker-compose.yml: declares network(s)
if grep -Eq '^[[:space:]]*networks:' srcs/docker-compose.yml; then
    ok "docker-compose.yml declares network(s)"
else
    fail "docker-compose.yml missing networks declaration (eval ends now)"
fi

# 4. Makefile / scripts: no --link
if grep -rn -- '--link' Makefile srcs/ git_push.sh 2>/dev/null | grep -q .; then
    fail "--link found in Makefile or scripts (eval ends now)"
else
    ok "No --link in Makefile or scripts"
fi

# 5. Dockerfiles: one per service, not empty, fixed base image, no keep-alive
SERVICES="mariadb wordpress nginx"
for svc in $SERVICES; do
    df="srcs/requirements/${svc}/Dockerfile"
    if [ ! -s "$df" ]; then
        fail "$df is missing or empty (eval ends now)"
        continue
    fi
    ok "$df exists and is not empty"

    if grep -Eq '^FROM (alpine:[0-9]+\.[0-9]+|debian:[0-9]+(-slim)?)' "$df"; then
        ok "$df builds from a fixed stable base image"
    else
        fail "$df does not start FROM a fixed alpine/debian release (eval ends now)"
    fi

    if grep -Ei 'tail -f|sleep infinity|while true' "$df" >/dev/null 2>&1; then
        fail "$df uses a forbidden keep-alive command (eval ends now)"
    else
        ok "$df has no forbidden keep-alive command"
    fi

    # Image name must match service name in compose
done

# 6. Entrypoint scripts: no background programs
for s in srcs/requirements/*/tools/*.sh; do
    [ -f "$s" ] || continue
    if grep -E '[[:space:]]&$|nginx[[:space:]]+&|bash[[:space:]]+&|sleep infinity|tail -f /dev' "$s" >/dev/null 2>&1; then
        fail "$s runs a program in background or infinite loop"
    else
        ok "$s entrypoint has no background / infinite-loop command"
    fi
done

# 7. Scripts: no infinite loops
if grep -rnE 'sleep infinity|tail -f /dev/null|tail -f /dev/random|while true' \
    Makefile srcs/ git_push.sh 2>/dev/null | grep -q .; then
    fail "Infinite-loop command found in project scripts"
else
    ok "No infinite-loop command in project scripts"
fi

# --------------------------------------------------------------------------
# Build & runtime checks (require Docker)
# --------------------------------------------------------------------------
echo ""
echo "--- Build & runtime checks ---"

if ! docker info >/dev/null 2>&1; then
    info "Docker daemon not reachable — skipping runtime checks"
else
    # Build all images
    if $COMPOSE build >/dev/null 2>&1; then
        ok "make build succeeded (all three images built locally)"
    else
        fail "make build failed"
    fi

    # Start the stack
    if $COMPOSE up -d >/dev/null 2>&1; then
        ok "make up succeeded (stack started)"
    else
        fail "make up failed"
    fi

    # Containers created / running
    RUNNING=$($COMPOSE ps --services 2>/dev/null | wc -l)
    if [ "$RUNNING" -ge 3 ]; then
        ok "All three services present in compose ps ($RUNNING)"
    else
        fail "Not all services running ($RUNNING found)"
    fi

    # Image names match service names
    for svc in $SERVICES; do
        if docker images --format '{{.Repository}}' 2>/dev/null | grep -qx "$svc"; then
            ok "Image name '$svc' matches service name"
        else
            fail "Image '$svc' not found locally"
        fi
    done

    # Custom network visible
    if docker network ls 2>/dev/null | grep -q inception; then
        ok "Custom 'inception' network visible in docker network ls"
    else
        fail "Custom 'inception' network not found"
    fi

    # Only NGINX publishes HTTP (80) and HTTPS (443)
    if docker port inception-nginx 80 >/dev/null 2>&1; then
        ok "NGINX publishes port 80 for the HTTPS redirect"
    else
        fail "NGINX does not publish port 80"
    fi
    if docker port inception-nginx 443 >/dev/null 2>&1; then
        ok "NGINX publishes port 443"
    else
        fail "NGINX does not publish port 443"
    fi
    # WordPress / MariaDB must have no published host ports
    for svc in wordpress mariadb; do
        if docker port "inception-${svc}" 2>/dev/null | grep -q .; then
            fail "$svc exposes a host port (should be network-only)"
        else
            ok "$svc has no published host port"
        fi
    done

    # NGINX: HTTP (80) redirects to HTTPS, HTTPS (443) responds, TLS 1.2/1.3.
    HTTP_STATUS=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 \
        "http://$DOMAIN/" 2>/dev/null || true)
    HTTP_REDIRECT=$(curl -s -o /dev/null -w '%{redirect_url}' --max-time 5 \
        "http://$DOMAIN/" 2>/dev/null || true)
    if [ "$HTTP_STATUS" = "301" ] && [ "${HTTP_REDIRECT#https://}" != "$HTTP_REDIRECT" ]; then
        ok "http://$DOMAIN redirects to HTTPS (301)"
    else
        fail "http://$DOMAIN did not redirect to HTTPS (status: ${HTTP_STATUS:-unreachable}, location: ${HTTP_REDIRECT:-none})"
    fi

    if curl -k -s -o /dev/null --max-time 5 https://"$DOMAIN" 2>/dev/null; then
        ok "https://$DOMAIN is reachable"
    else
        fail "https://$DOMAIN is not reachable"
    fi

    if openssl s_client -connect "$DOMAIN:443" -servername "$DOMAIN" </dev/null 2>/dev/null \
        | openssl x509 -noout -dates >/dev/null 2>&1; then
        ok "TLS certificate presented for $DOMAIN"
    else
        fail "No valid TLS certificate on $DOMAIN:443"
    fi

    if openssl s_client -connect "$DOMAIN:443" -servername "$DOMAIN" </dev/null 2>/dev/null \
        | openssl x509 -noout -text 2>/dev/null | grep -Ei 'TLSv1\.2|TLSv1\.3' >/dev/null 2>&1; then
        ok "TLS 1.2 / 1.3 in use"
    else
        info "Could not confirm TLS 1.2/1.3 (manual check with openssl s_client recommended)"
    fi

    # WordPress not showing installation page
    WP_PAGE=$(curl -k -s --max-time 5 "https://$DOMAIN/" 2>/dev/null || true)
    if echo "$WP_PAGE" | grep -iq 'wp-install\|installation\|wp-admin/install'; then
        fail "WordPress installation page still showing (site not configured)"
    else
        ok "WordPress site appears configured (no install page)"
    fi

    # Local bind-backed volumes expose their host source in Options.device.
    for vol in db_data wordpress_data; do
        if docker volume inspect "$vol" >/dev/null 2>&1; then
            VPATH=$(docker volume inspect --format '{{ .Options.device }}' "$vol" 2>/dev/null || true)
            case "$VPATH" in
                "$DATA_ROOT"/*)
                    ok "Volume $vol stored under $DATA_ROOT ($VPATH)"
                    ;;
                *)
                    fail "Volume $vol host device '$VPATH' not under $DATA_ROOT"
                    ;;
            esac
        else
            # Compose may prefix volume names
            info "Volume '$vol' not found by short name (check docker volume ls)"
        fi
    done

    # Restart policies
    for svc in $SERVICES; do
        RP=$(docker inspect --format '{{.HostConfig.RestartPolicy.Name}}' \
            "inception-${svc}" 2>/dev/null || true)
        if [ "$RP" = "unless-stopped" ] || [ "$RP" = "always" ]; then
            ok "$svc has restart policy '$RP'"
        else
            info "$svc restart policy is '$RP' (expected unless-stopped)"
        fi
    done
fi

# --------------------------------------------------------------------------
# Documentation checks
# --------------------------------------------------------------------------
echo ""
echo "--- Documentation checks ---"

# README first line format
FIRST_LINE=$(head -n 1 README.md 2>/dev/null)
if echo "$FIRST_LINE" | grep -q 'created as part of the 42 curriculum by'; then
    ok "README first line follows required format"
else
    fail "README first line missing required format"
fi

# README sections
for sec in Description Instructions Resources; do
    if grep -iq "^# $sec\|^## $sec" README.md 2>/dev/null; then
        ok "README contains '$sec' section"
    else
        fail "README missing '$sec' section"
    fi
done

if grep -iq 'AI' README.md 2>/dev/null; then
    ok "README mentions AI usage"
else
    info "README does not mention AI usage"
fi

# USER_DOC.md and DEV_DOC.md present
for doc in USER_DOC.md DEV_DOC.md; do
    if [ -s "$doc" ]; then
        ok "$doc present and non-empty"
    else
        fail "$doc missing or empty"
    fi
done

# --------------------------------------------------------------------------
# Summary
# --------------------------------------------------------------------------
echo ""
echo "============================================================"
echo " Eval summary: $PASS passed, $FAIL failed, $INFO info/manual"
if [ "$FAIL" -eq 0 ]; then
    echo " Result: ALL AUTOMATED CHECKS PASSED"
    echo " (Remember: defense, browser access, and VM-reboot persistence"
    echo "  are manual steps described in eval.txt.)"
else
    echo " Result: $FAIL check(s) FAILED — fix before evaluation"
fi
echo "============================================================"

exit "$FAIL"
