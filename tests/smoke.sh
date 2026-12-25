#!/usr/bin/env bash
# Smoke test: starts the stack from compose.dev.yml with dummy secrets and checks
# what needs no EVE character, no live ESI and no other outside service.
#
#   tests/smoke.sh
#
# Needs Docker with Compose 2.24 or newer, curl and the two submodules.
# It runs as its own compose project and removes it, volumes included, at the
# end. A dev stack on the same machine is not touched.
#
# Settings (environment variables):
#   SMOKE_PORT      host port for the test stack (default 8089)
#   SMOKE_NO_BUILD  1: use the images named below instead of building them
#   SMOKE_PF_IMAGE  pathfinder image (default pf-smoke-pathfinder)
#   SMOKE_WS_IMAGE  websocket image (default pf-smoke-websocket)
#   SMOKE_KEEP      1: leave the stack running at the end, to look at it
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1

PROJECT=pf-smoke
export SMOKE_PORT="${SMOKE_PORT:-8089}"
BASE="http://localhost:${SMOKE_PORT}"
# Compose puts shell variables before the env file, so drop any that would
# override the dummy values (for example from a sourced .env).
while IFS='=' read -r name _; do
    case "$name" in [A-Z]*) unset "$name" ;; esac
done <.env.example

TMP="$(mktemp -d)"
export SMOKE_ENV_FILE="$TMP/env"
FAILED=0
PASSED=0

dc() {
    docker compose -p "$PROJECT" --env-file "$SMOKE_ENV_FILE" \
        -f compose.dev.yml -f tests/compose.smoke.yml "$@"
}

pass() { PASSED=$((PASSED + 1)); printf 'ok    %s\n' "$1"; }
fail() { FAILED=$((FAILED + 1)); printf 'FAIL  %s\n' "$1"; }

# check NAME EXPECTED ACTUAL
check() {
    if [ "$2" = "$3" ]; then pass "$1"; else fail "$1 (expected $2, got $3)"; fi
}

# has NAME PATTERN FILE / hasnt NAME PATTERN FILE (extended regex, any case)
has() {
    if grep -qiE -e "$2" "$3"; then pass "$1"; else fail "$1 (no match for: $2)"; fi
}
# An empty file means the command that filled it failed, so that fails too.
hasnt() {
    if [ ! -s "$3" ]; then
        fail "$1 (nothing to search)"
    elif grep -qiE -e "$2" "$3"; then
        fail "$1 (found: $(grep -iE -m1 -e "$2" "$3" | cut -c1-200))"
    else
        pass "$1"
    fi
}

die() {
    echo "FATAL: $1" >&2
    FAILED=$((FAILED + 1))
    exit 1
}

cleanup() {
    status=$?
    if [ "$FAILED" -gt 0 ] || [ "$status" -ne 0 ]; then
        echo '--- container logs (last 100 lines each) ---'
        dc logs --no-color --tail 100
    fi
    if [ "${SMOKE_KEEP:-0}" = 1 ]; then
        echo "Stack left running on $BASE. Env file: $SMOKE_ENV_FILE"
        echo "Remove it with: SMOKE_ENV_FILE=$SMOKE_ENV_FILE docker compose -p $PROJECT" \
            "--env-file $SMOKE_ENV_FILE -f compose.dev.yml -f tests/compose.smoke.yml down -v"
    else
        dc down -v --remove-orphans >/dev/null 2>&1
        rm -rf "$TMP"
    fi
}

# --- requests ---------------------------------------------------------------

# Every request comes from its own client IP, so one check cannot use up the
# rate limit of the next. nginx trusts X-Forwarded-For from the Docker network.
# The number goes up in this shell, so do not call req inside $( ).
CLIENT=0
# req PATH [curl options]: sets CODE; body in $TMP/body, headers in $TMP/headers
req() {
    local path="$1"
    shift
    CLIENT=$((CLIENT + 1))
    CODE="$(curl -sS --path-as-is --max-time "${REQ_TIMEOUT:-30}" \
        -H "X-Forwarded-For: 198.51.$((CLIENT / 250)).$((CLIENT % 250 + 1))" \
        -D "$TMP/headers" -o "$TMP/body" -w '%{http_code}' "$@" "$BASE$path")"
}

# expect CODE PATH [curl options]
expect() {
    local want="$1" path="$2"
    shift 2
    req "$path" "$@"
    check "$path -> $want${REQ_NOTE:+ ($REQ_NOTE)}" "$want" "$CODE"
}

# burst COUNT CLIENT_IP PATH [curl options]: status codes, one per line
burst() {
    local count="$1" ip="$2" path="$3"
    shift 3
    curl -s --parallel --parallel-immediate --parallel-max 200 \
        -H "X-Forwarded-For: $ip" -o /dev/null -w '%{http_code}\n' "$@" "$BASE$path?n=[1-$count]"
}

# WebSocket handshake: sets CODE; extra curl options (Origin) as arguments.
# A 101 keeps the connection open, so curl always stops at --max-time.
ws_code() {
    CLIENT=$((CLIENT + 1))
    CODE="$(curl -s --http1.1 --max-time 3 -o /dev/null -w '%{http_code}' \
        -H "X-Forwarded-For: 198.51.$((CLIENT / 250)).$((CLIENT % 250 + 1))" \
        -H 'Connection: Upgrade' -H 'Upgrade: websocket' -H 'Sec-WebSocket-Version: 13' \
        -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' "$@" "$BASE/ws/map/update")"
}

# wait_for SECONDS COMMAND...
wait_for() {
    local end=$((SECONDS + $1))
    shift
    until "$@" >/dev/null 2>&1; do
        [ "$SECONDS" -lt "$end" ] || return 1
        sleep 2
    done
}
app_up() { curl -sf --max-time 5 -H 'X-Forwarded-For: 192.0.2.1' -o /dev/null "$BASE/"; }
# over TCP: during the first start MariaDB listens on its socket only
db_up() { dc exec -T pf-db sh -c 'mariadb -h127.0.0.1 -uroot -p"$MYSQL_ROOT_PASSWORD" -e "SELECT 1"'; }
ws_up() {
    ws_code -H 'Origin: http://localhost'
    [ "$CODE" = 101 ]
}

# --- env file ---------------------------------------------------------------

[ -f pathfinder/composer.json ] && [ -f websocket/composer.json ] \
    || die 'submodules are missing: git submodule update --init'

random_hex() { od -An -N"$1" -tx1 /dev/urandom | tr -d ' \n'; }
APP_PASSWORD="$(random_hex 16)"
REDIS_PASSWORD="$(random_hex 32)"

cp .env.example "$SMOKE_ENV_FILE"
# set_env NAME VALUE: the variable must be in .env.example
set_env() {
    grep -q "^$1=" "$SMOKE_ENV_FILE" || die "$1 is not in .env.example"
    sed -i "s|^$1=.*|$1=\"$2\"|" "$SMOKE_ENV_FILE"
}
set_env DOMAIN localhost
set_env APP_PASSWORD "$APP_PASSWORD"
set_env PF_SETUP_ENABLED 1
set_env MYSQL_PASSWORD "$(random_hex 32)"
set_env REDIS_PASSWORD "$REDIS_PASSWORD"
set_env SESSION_COOKIE_SECURE 0
set_env CCP_SSO_CLIENT_ID smoke-test-client
set_env CCP_SSO_SECRET_KEY smoke-test-secret
set_env TOKEN_ENCRYPTION_KEY "$(random_hex 32)"
set_env WS_TOKEN_SECRET "$(random_hex 32)"
set_env WS_ALLOWED_ORIGINS localhost

trap cleanup EXIT

# --- start ------------------------------------------------------------------

dc down -v --remove-orphans >/dev/null 2>&1
if [ "${SMOKE_NO_BUILD:-0}" != 1 ]; then
    dc build || die 'image build failed'
fi

echo '== entrypoint guards'
# guard NAME=VALUE VARIABLE: pf must exit with a FATAL line that names VARIABLE
guard() {
    if dc run --rm --no-deps -T -e "$1" pf echo started >"$TMP/guard" 2>&1; then
        fail "pf refuses $1 (it started)"
    else
        has "pf refuses $1" "^FATAL: .*$2" "$TMP/guard"
    fi
}
guard APP_PASSWORD= APP_PASSWORD
guard CCP_SSO_SECRET_KEY= CCP_SSO_SECRET_KEY
guard WS_TOKEN_SECRET= WS_TOKEN_SECRET
guard WS_TOKEN_SECRET=abc WS_TOKEN_SECRET
guard TOKEN_ENCRYPTION_KEY= TOKEN_ENCRYPTION_KEY
guard TOKEN_ENCRYPTION_KEY=abc TOKEN_ENCRYPTION_KEY
guard MYSQL_PASSWORD= MYSQL_PASSWORD
for list in CHAR CORP ALLIANCE; do
    guard "PF_LOGIN_WHITELIST_$list=1" "PF_LOGIN_WHITELIST_$list"
done
if dc run --rm --no-deps -T pf echo started >"$TMP/guard" 2>&1; then
    pass 'pf accepts a good env file'
else
    fail "pf accepts a good env file: $(tail -n 3 "$TMP/guard")"
fi

dc up -d --no-build || die 'the stack did not start'
wait_for 180 app_up || die "no 200 from $BASE/ after 3 minutes"
wait_for 180 db_up || die 'MariaDB did not come up'
wait_for 60 ws_up || fail 'WebSocket handshake did not answer 101 within a minute'

echo '== login page, assets and response headers'
expect 200 /
has 'login page links the goryn-clade repository' 'github\.com/goryn-clade/pathfinder' "$TMP/body"
hasnt 'login page has no exodus4d or samoneilll repository link' 'github\.com/(exodus4d|samoneilll)' "$TMP/body"
assets="$(grep -oE '(href|src|data-src)="/public/[^"]+\.(css|js|png|jpg|webp|svg)[^"]*"' "$TMP/body" | cut -d'"' -f2 | sort -u)"
version="$(grep -oE '/public/(js|css|img)/v[^/"]+' "$TMP/body" | head -n 1 | sed 's|.*/||')"
[ -n "$assets" ] && [ -n "$version" ] || fail 'login page references no versioned assets'
for asset in $assets; do
    req "$asset"
    [ "$CODE" = 200 ] || fail "$asset -> 200 (got $CODE)"
done
pass "fetched $(echo "$assets" | wc -w) assets of the login page"

req /
for header in '^Strict-Transport-Security: max-age=31536000' '^Referrer-Policy: strict-origin-when-cross-origin' \
    '^Permissions-Policy: ' '^X-Frame-Options: ' '^X-Content-Type-Options: nosniff' \
    '^Set-Cookie: pathfinder_session=.*HttpOnly' '^Set-Cookie: pathfinder_session=.*SameSite=Lax'; do
    has "/ sends ${header#^}" "$header" "$TMP/headers"
done
hasnt '/ sends no X-Powered-By' '^X-Powered-By:' "$TMP/headers"
hasnt '/ sends no nginx version' '^Server: nginx/' "$TMP/headers"

js="/public/js/$version/app/mappage.js"
expect 200 "$js" -H 'Accept-Encoding: gzip'
has "$js is sent as gzip" '^Content-Encoding: gzip' "$TMP/headers"
REQ_NOTE=br expect 200 "$js" -H 'Accept-Encoding: br'
has "$js is sent as brotli" '^Content-Encoding: br' "$TMP/headers"
for path in "$js" /public/templates/ui/character_panel.html; do
    expect 200 "$path"
    has "$path is revalidated" '^Cache-Control: no-cache' "$TMP/headers"
    etag="$(grep -i '^ETag:' "$TMP/headers" | cut -d' ' -f2- | tr -d '\r')"
    REQ_NOTE=If-None-Match expect 304 "$path" -H "If-None-Match: $etag"
done
for path in /favicon.ico /apple-touch-icon.png /browserconfig.xml; do
    expect 200 "$path"
    has "$path is cached for 5 days" '^Cache-Control: max-age=432000' "$TMP/headers"
done

echo '== only index.php runs, internal files are not served'
for path in /vendor/bcosca/fatfree-core/test.php /tmp/x.php /app/Controller/Setup.php /rector.php \
    /composer.json /composer.lock /Composer.lock /vendor/composer/installed.json /package.json \
    /package-lock.json /gulpfile.js /app/config.ini /app/pathfinder.ini /logs/ /export/ /history/; do
    expect 404 "$path"
done
for path in /phpstan.neon /phpstan-baseline.neon /PHPSTAN.NEON /x.ini /x.log /.env /.git/config; do
    expect 403 "$path"
done
expect 302 /map
for path in /Api/User/getEveServerStatus /API/User/getEveServerStatus /api/Nope/get; do
    expect 404 "$path" -H 'X-Requested-With: XMLHttpRequest'
done
expect 403 /api/Killboard/r2z2/1 -H 'X-Requested-With: XMLHttpRequest'

echo '== /sso/ answers only the SSO actions'
for action in saveAccount deleteAccount openIngameWindow getCookieCharacter revokeRefreshToken \
    unload logout LOGOUT login beforeroute; do
    expect 404 "/sso/$action"
done
for action in requestAuthorization requestAdminAuthorization callbackAuthorization; do
    expect 302 "/sso/$action"
done

echo '== setup needs a password'
for path in /setup /SETUP /Setup /setup/ /setup%2F /SeTuP/; do
    expect 401 "$path"
done
for path in /api/Setup/cronTable /api/%53etup/cronTable; do
    expect 401 "$path" -X POST -H 'X-Requested-With: XMLHttpRequest'
done
expect 404 /API/Setup/cronTable -X POST -H 'X-Requested-With: XMLHttpRequest'
REQ_NOTE='with password' expect 404 /SETUP -u "pf:$APP_PASSWORD"
REQ_NOTE='wrong password' expect 401 /setup -u pf:wrong

jar="$TMP/cookies"
REQ_NOTE='with password' expect 200 /setup -u "pf:$APP_PASSWORD" -c "$jar" -b "$jar"
token="$(grep -oE 'data-setup-token="[0-9a-f]{64}"' "$TMP/body" | cut -d'"' -f2)"
if [ -n "$token" ]; then pass '/setup has a session token'; else fail '/setup has a session token'; fi
hasnt '/setup does not contain APP_PASSWORD' "$APP_PASSWORD" "$TMP/body"
has '/setup reaches the WebSocket server over TCP' 'PING OK' "$TMP/body"

cron_table() { # WANT NOTE TOKEN
    REQ_NOTE="$2" expect "$1" /api/Setup/cronTable -b "$jar" \
        -H 'X-Requested-With: XMLHttpRequest' --data "token=$3"
}
cron_table 200 'session token' "$token"
cron_table 401 'wrong token' 0000
cron_table 401 'APP_PASSWORD as token' "$APP_PASSWORD"

echo '== setup creates the database schema'
# setup_action WANT NOTE QUERY TOKEN
setup_action() {
    REQ_TIMEOUT=600 REQ_NOTE="$2" expect "$1" "/setup?$3" -u "pf:$APP_PASSWORD" -b "$jar" \
        --data "token=$4"
}
REQ_NOTE='GET action' expect 405 "/setup?action=createDB&db=PF&token=0000" -u "pf:$APP_PASSWORD" -b "$jar"
setup_action 401 'wrong token' 'action=createDB&db=PF' 0000
for db in PF UNIVERSE; do
    setup_action 302 'create database' "action=createDB&db=$db" "$token"
    setup_action 302 'set up tables' "action=bootstrapDB&db=$db" "$token"
done
tables() {
    dc exec -T pf-db sh -c 'mariadb -uroot -p"$MYSQL_ROOT_PASSWORD" -N -e \
        "SELECT CONCAT(table_schema, \".\", table_name) FROM information_schema.tables"'
}
tables >"$TMP/tables"
for table in pathfinder.map pathfinder.character eve_universe.system; do
    has "table $table exists" "^${table//./\\.}\$" "$TMP/tables"
done
REQ_NOTE='with schema' expect 200 /setup -u "pf:$APP_PASSWORD" -b "$jar"
dc logs --no-color pf >"$TMP/pf.log" 2>&1
hasnt 'the setup token is not in the logs' "${token:-no-token}" "$TMP/pf.log"

echo '== rate limits'
# /api/: two clients at the same time, only the noisy one is limited
burst 300 203.0.113.1 /api/smoke/none >"$TMP/burst" &
burst_pid=$!
burst 5 203.0.113.2 /api/smoke/none >"$TMP/quiet"
wait "$burst_pid"
has '/api/ limits a burst from one client (503)' '^503$' "$TMP/burst"
check '/api/ does not limit a second client' 5 "$(grep -c '^404$' "$TMP/quiet")"
burst 400 203.0.113.3 /api/Killboard/r2z2/1 -H 'X-Requested-With: XMLHttpRequest' >"$TMP/burst"
has 'the killboard proxy limits a burst from one client (503)' '^503$' "$TMP/burst"
burst 100 203.0.113.4 / >"$TMP/burst"
has 'pages limit a burst from one client (429)' '^429$' "$TMP/burst"
dc logs --no-color pf >"$TMP/pf.log" 2>&1
has 'the nginx log shows the client IP from the proxy' '203\.0\.113\.1 ' "$TMP/pf.log"

echo '== WebSocket'
ws_code -H 'Origin: http://localhost'
check 'handshake with an allowed Origin' 101 "$CODE"
ws_code -H 'Origin: http://evil.example'
check 'handshake with another Origin' 403 "$CODE"
ws_code
check 'handshake without an Origin' 403 "$CODE"
dc logs --no-color pf-socket >"$TMP/socket.log" 2>&1
hasnt 'pf-socket logs no PHP errors' 'PHP (Fatal|Warning|Notice|Deprecated)|Undefined array key|Deprecated:|Fatal error' "$TMP/socket.log"
uid="$(dc exec -T pf-socket stat -c %u /proc/1 | tr -d '\r')"
if [[ "$uid" =~ ^[1-9][0-9]*$ ]]; then
    pass 'pf-socket does not run as root'
else
    fail "pf-socket does not run as root (uid: ${uid:-unknown})"
fi

echo '== containers'
dc exec -T pf php -m >"$TMP/modules"
for module in gd intl pdo_mysql redis igbinary sodium 'Zend OPcache'; do
    has "PHP has $module" "^$module\$" "$TMP/modules"
done
dc exec -T pf nginx -T >"$TMP/nginx" 2>&1
has 'nginx raises its file limit' 'worker_rlimit_nofile +40000' "$TMP/nginx"
dc top >"$TMP/ps"
hasnt 'the Redis password is on no command line' "$REDIS_PASSWORD" "$TMP/ps"

redis_up() {
    [ "$(dc exec -T pf-redis sh -c 'REDISCLI_AUTH="$REDIS_PASSWORD" valkey-cli ping' | tr -d '\r')" = PONG ]
}
for attempt in 1 2; do
    dc restart pf-redis >/dev/null 2>&1
    if wait_for 30 redis_up; then
        pass "pf-redis answers after restart $attempt"
    else
        fail "pf-redis answers after restart $attempt"
    fi
done
dc logs --no-color pf-redis >"$TMP/redis.log" 2>&1
hasnt 'pf-redis logs no permission error' 'permission denied' "$TMP/redis.log"
expect 200 /

dc restart pf-socket >/dev/null 2>&1
if wait_for 30 ws_up; then
    pass 'WebSocket works after a pf-socket restart, without a pf restart'
else
    fail 'WebSocket works after a pf-socket restart, without a pf restart'
fi

# cron jobs may call ESI, so only PHP's own messages from web requests count
dc logs --no-color pf >"$TMP/pf.log" 2>&1
hasnt 'pf logs no PHP errors' 'PHP (Fatal error|Parse error|Warning|Notice|Deprecated)' "$TMP/pf.log"
hasnt 'supervisord logs no CRIT line' ' CRIT ' "$TMP/pf.log"
hasnt 'nginx answered no request with a 500' '" 500 [0-9]+ "' "$TMP/pf.log"

ini() { dc exec -T pf grep -E "^$1 " /var/www/html/pathfinder/app/pathfinder.ini | tr -d ' \r'; }
check 'PF_SESSION_SHARING defaults to 0' 'SESSION_SHARING=0' "$(ini SESSION_SHARING)"

echo '== setup switched off'
set_env PF_SETUP_ENABLED 0
set_env PF_SESSION_SHARING 1
dc up -d --no-build --no-deps pf >/dev/null 2>&1
wait_for 90 app_up || fail 'pf did not come back with setup off'
check 'PF_SESSION_SHARING=1 reaches pathfinder.ini' 'SESSION_SHARING=1' "$(ini SESSION_SHARING)"
REQ_NOTE='setup off' expect 404 /setup -u "pf:$APP_PASSWORD"
cron_table 404 'setup off' "$token"

echo
echo "$PASSED passed, $FAILED failed"
[ "$FAILED" -eq 0 ]
