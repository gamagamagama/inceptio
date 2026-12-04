# NGINX service image — built from the penultimate stable Debian release (Debian 12 Bookworm slim).
FROM debian:12-slim

ARG DOMAIN_NAME=mgavorni.42.fr

# Install NGINX + OpenSSL (to generate a local self-signed TLS certificate).
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        nginx \
        openssl \
    && rm -rf /var/lib/apt/lists/* \
    && mkdir -p /etc/nginx/ssl /var/www/html /run/nginx

# Generate a self-signed TLS certificate for local testing.
RUN openssl req -x509 -nodes -days 365 \
        -newkey rsa:2048 \
        -keyout /etc/nginx/ssl/nginx.key \
        -out /etc/nginx/ssl/nginx.crt \
        -subj "/CN=${DOMAIN_NAME}"

# NGINX virtual host: TLS 1.2/1.3 only, port 443, PHP proxy to wordpress:9000.
COPY conf/nginx.conf /etc/nginx/conf.d/default.conf

EXPOSE 443

# Run NGINX in the foreground as PID 1 (daemon off).
CMD ["nginx", "-g", "daemon off;"]
