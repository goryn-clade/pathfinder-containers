FROM composer:2 AS build
COPY websocket /app
WORKDIR /app

# Install exactly the versions in composer.lock.
RUN composer install --no-dev --optimize-autoloader

# PHP image the WebSocket server runs. Keep it on the same PHP line as pathfinder.Dockerfile.
# It floats on 8.5, so a rebuild picks up the newest 8.5.x patch.
# composer:2 alone would follow the newest PHP on every rebuild.
# Write the tag out in full: Dependabot does not follow an ARG into FROM.
FROM php:8.5-cli-alpine AS final
COPY --from=build /app /app
COPY static/websocket/entrypoint.sh /entrypoint.sh
# Upgrade the base image's packages for security fixes; pathfinder.Dockerfile does too.
# --no-cache fetches fresh indexes, so no separate apk update is needed.
# su-exec lets the entrypoint drop from root to nobody after fixing log ownership.
RUN apk upgrade --no-cache \
    && apk add --no-cache su-exec \
    && chmod 0755 /entrypoint.sh
WORKDIR /app

# The server runs as nobody, not root. See static/websocket/entrypoint.sh.
ENTRYPOINT ["/entrypoint.sh"]
