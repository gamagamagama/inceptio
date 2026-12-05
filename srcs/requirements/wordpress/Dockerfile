# WordPress + php-fpm service image — built from the penultimate stable Debian release (Debian 12 Bookworm slim).
FROM debian:12-slim

# Debian 12 ships PHP 8.2.
ARG PHP_VER=8.2

# Install PHP-FPM + WordPress runtime dependencies + wp-cli.
# No NGINX in this image.
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        php${PHP_VER}-fpm \
        php${PHP_VER}-mysqli \
        php${PHP_VER}-pdo \
        php${PHP_VER}-mysql \
        php${PHP_VER}-curl \
        php${PHP_VER}-xml \
        php${PHP_VER}-mbstring \
        php${PHP_VER}-gd \
        php${PHP_VER}-zip \
        php${PHP_VER}-intl \
        php${PHP_VER}-curl \
        mariadb-client \
        curl \
        tar \
        ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# wp-cli (WordPress management, installed into PATH).
RUN curl -o /usr/local/bin/wp https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar \
    && chmod +x /usr/local/bin/wp \
    && wp --info >/dev/null 2>&1 || true

# PHP-FPM pool: listen on the Docker network so NGINX can reach wordpress:9000.
COPY conf/www.conf /etc/php/${PHP_VER}/fpm/pool.d/www.conf

# WordPress installation entrypoint.
COPY tools/setup_wp.sh /usr/local/bin/setup_wp.sh
RUN chmod +x /usr/local/bin/setup_wp.sh

WORKDIR /var/www/html
EXPOSE 9000

ENTRYPOINT ["setup_wp.sh"]
