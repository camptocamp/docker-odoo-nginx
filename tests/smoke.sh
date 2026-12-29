#!/usr/bin/env bash
# Smoke test of the image: runs it in front of a stub Odoo that answers with
# the request headers it received, then checks the rendered configuration, the
# headers that reach Odoo and the headers sent back to the client.
#
# Usage: tests/smoke.sh [IMAGE]
# Without IMAGE, the image is built from ./nginx first. Needs docker and curl.
set -euo pipefail

cd "$(dirname "$0")/.."

IMAGE=${1:-}
if [ -z "$IMAGE" ]; then
  IMAGE=odoo-nginx:smoke
  docker build -t "$IMAGE" ./nginx
fi

PREFIX=odoo-nginx-smoke-$$
NETWORK=$PREFIX
STUB=$PREFIX-odoo
PROXY=$PREFIX-nginx
PROXY_REAL_IP=$PREFIX-nginx-real-ip
# Basic auth of the extra location: user "smoke", password "secret"
# shellcheck disable=SC2016
HTPASSWD='smoke:$apr1$smoketst$iDWqscikzNJN7SEXpJo8f1'
# Client address forwarded by a (fake) proxy in front of nginx
CLIENT_IP=203.0.113.7
HOST=shop.example.com

FAILED=0

cleanup() {
  docker rm -fv "$PROXY" "$PROXY_REAL_IP" "$STUB" >/dev/null 2>&1 || true
  docker network rm "$NETWORK" >/dev/null 2>&1 || true
}
trap cleanup EXIT

ok() { echo "  ok   $*"; }
ko() { echo "  FAIL $*"; FAILED=$((FAILED + 1)); }

# request PATH [CURL_ARGS...]: send a request through nginx, keep the response
# status, headers and body for the expect_* functions below.
request() {
  local path=$1
  shift
  echo "$path $*"
  local out
  out=$(curl -sS -D - -H "Host: $HOST" -H "X-Forwarded-For: $CLIENT_IP" \
    -H "X-Forwarded-Proto: https" "$@" "$BASE_URL$path" | tr -d '\r')
  STATUS=$(printf '%s\n' "$out" | head -n1 | cut -d' ' -f2)
  HEADERS=$(printf '%s\n' "$out" | sed '/^$/q')
  BODY=$(printf '%s\n' "$out" | sed '1,/^$/d')
}

# Value of the response header NAME of the last request
response_header() {
  printf '%s\n' "$HEADERS" | grep -i "^$1:" | head -n1 | cut -d: -f2- | sed 's/^ *//' || true
}

# Value of the request header NAME received by the stub Odoo
sent_header() {
  printf '%s\n' "$BODY" | grep -i "^$1=" | head -n1 | cut -d= -f2- || true
}

expect_status() {
  if [ "$STATUS" = "$1" ]; then ok "status $1"; else ko "status: expected $1, got $STATUS"; fi
}

# expect_sent NAME VALUE: Odoo received the header NAME with VALUE
expect_sent() {
  local got
  got=$(sent_header "$1")
  if [ "$got" = "$2" ]; then ok "Odoo got $1: $2"; else ko "Odoo got $1: expected '$2', got '$got'"; fi
}

# expect_sent_set NAME: Odoo received the header NAME, with any value
expect_sent_set() {
  local got
  got=$(sent_header "$1")
  if [ -n "$got" ]; then ok "Odoo got $1: $got"; else ko "Odoo got no $1"; fi
}

# expect_header NAME VALUE: the response has the header NAME with VALUE
expect_header() {
  local got
  got=$(response_header "$1")
  if [ "$got" = "$2" ]; then ok "$1: $2"; else ko "$1: expected '$2', got '$got'"; fi
}

# expect_header_match NAME REGEX: the response header NAME matches REGEX
expect_header_match() {
  local got
  got=$(response_header "$1")
  if grep -Eq "$2" <<<"$got"; then ok "$1 matches /$2/"; else ko "$1: expected /$2/, got '$got'"; fi
}

# Odoo received the complete set of forwarded headers, and the
# X-Forwarded-Proto of the client unchanged
expect_forwarded_headers() {
  expect_sent host "$HOST"
  expect_sent x-forwarded-host "$HOST"
  expect_sent_set x-real-ip
  expect_sent x-forwarded-for "$CLIENT_IP, $(sent_header x-real-ip)"
  expect_sent x-forward-for ""
  expect_sent x-forwarded-proto https
}

# The response has exactly one Strict-Transport-Security header
expect_hsts() {
  local count
  count=$(grep -ci '^strict-transport-security:' <<<"$HEADERS" || true)
  if [ "$count" -gt 1 ]; then ko "$count Strict-Transport-Security headers"; fi
  expect_header Strict-Transport-Security "max-age=31536000; includeSubDomains"
}

# start_proxy NAME [DOCKER_RUN_ARGS...]: run the image as NAME, wait until it
# answers and point BASE_URL to it
start_proxy() {
  local name=$1
  shift
  docker run -d --name "$name" --network "$NETWORK" -p 127.0.0.1::80 "$@" "$IMAGE" >/dev/null
  BASE_URL="http://$(docker port "$name" 80/tcp | head -n1)"
  for _ in $(seq 1 30); do
    curl -fsS -o /dev/null "$BASE_URL/monitoring/status" 2>/dev/null && return
    sleep 1
  done
  docker logs "$name"
  echo "nginx did not start" >&2
  exit 1
}

setup() {
  docker network create "$NETWORK" >/dev/null
  docker run -d --name "$STUB" --network "$NETWORK" --network-alias odoo \
    -v "$PWD/tests/stub-odoo.conf:/etc/nginx/nginx.conf:ro" \
    --entrypoint nginx "$IMAGE" -g 'daemon off;' >/dev/null
  start_proxy "$PROXY" \
    -e NGX_ODOO_EXTRA_LOCATION='["/extra"]' \
    -e NGX_HTPASSWD="$HTPASSWD" \
    -e NGX_ODOO_PDFCONTENT=1
}

test_config() {
  local out
  echo "nginx -t"
  if out=$(docker exec "$PROXY" nginx -t 2>&1); then ok "nginx -t"; else ko "nginx -t"; echo "$out"; fi

  echo "cache size on disk"
  if docker exec "$PROXY" grep -q 'max_size=1g ' /etc/nginx/nginx.conf; then
    ok "max_size=1g"
  else
    ko "no max_size=1g in proxy_cache_path"
  fi

  echo "nginx -t with the other options"
  if out=$(docker run --rm --network "$NETWORK" \
    -e NGINX_RESOLVER=NO \
    -e NGX_REAL_IP_FROM=10.0.0.0/8 \
    -e NGX_ODOO_SECURE_COOKIES=1 \
    "$IMAGE" nginx -t 2>&1); then
    ok "nginx -t"
  else
    ko "nginx -t"
    echo "$out"
  fi
}

test_root() {
  request /web
  expect_status 200
  expect_sent port 8069
  expect_forwarded_headers
  expect_hsts
}

test_monitoring() {
  request /monitoring/status
  expect_status 200
  expect_sent port 8069
  expect_forwarded_headers
  expect_hsts
}

test_pdf_content() {
  request /documents/pdf_content/1
  expect_status 200
  expect_sent port 8069
  expect_forwarded_headers
  expect_hsts
}

test_session_cookie() {
  request /web/login
  expect_status 200
  expect_hsts
  expect_header_match Set-Cookie '^session_id=smoke;.*; Secure; SameSite=Lax$'
}

test_websocket() {
  request /websocket -H "Upgrade: websocket" -H "Connection: Upgrade"
  expect_status 200
  expect_sent port 8072
  expect_sent upgrade websocket
  expect_sent connection upgrade
  expect_forwarded_headers
  expect_hsts
}

test_longpolling() {
  request /longpolling/poll
  expect_status 200
  expect_sent port 8072
  expect_forwarded_headers
  expect_hsts
}

test_cache() {
  local path
  for path in /web/assets/1/web.assets_frontend.min.js /web/static/src/smoke.js; do
    request "$path"
    expect_status 200
    expect_header X-Cache-Status MISS
    expect_forwarded_headers
    expect_hsts
    request "$path"
    expect_header X-Cache-Status HIT
  done
}

test_extra_location() {
  request /extra
  expect_status 401
  expect_hsts
  request /extra -u smoke:secret
  expect_status 200
  expect_sent port 8069
  expect_forwarded_headers
  expect_hsts
}

test_fs_x_sendfile_internal() {
  request /fs_x_sendfile/https/storage.example.com/file
  expect_status 404
  expect_hsts
}

# Files served by Odoo with X-Accel-Redirect: the public and immutable ones
# are cached, the others reach the storage with their Range header
test_fs_x_sendfile() {
  request /web/content/public
  expect_status 200
  expect_header X-Cache-Status MISS
  expect_header Cache-Control "public, max-age=31536000, immutable"
  expect_hsts
  request /web/content/public
  expect_status 200
  expect_header X-Cache-Status HIT
  request /web/content/private -H "Range: bytes=0-9"
  expect_status 206
  expect_header X-Cache-Status ""
  expect_header Cache-Control "private, max-age=0"
  expect_hsts
}

# Behind a trusted proxy (NGX_REAL_IP_FROM), Odoo and the access log get the
# client's address from X-Forwarded-For, on /websocket too
test_real_ip() {
  local base_url=$BASE_URL
  echo "with NGX_REAL_IP_FROM"
  start_proxy "$PROXY_REAL_IP" -e NGX_REAL_IP_FROM=0.0.0.0/0
  request /websocket -H "Upgrade: websocket" -H "Connection: Upgrade"
  expect_status 200
  expect_sent x-real-ip "$CLIENT_IP"
  local log
  log=$(docker logs "$PROXY_REAL_IP" 2>/dev/null | grep '"request": "/websocket"' || true)
  if grep -q "\"clientip\": \"$CLIENT_IP\"" <<<"$log"; then
    ok "access log has clientip $CLIENT_IP"
  else
    ko "access log has no clientip $CLIENT_IP for /websocket"
  fi
  BASE_URL=$base_url
}

setup
test_config
test_root
test_monitoring
test_pdf_content
test_session_cookie
test_websocket
test_longpolling
test_cache
test_extra_location
test_fs_x_sendfile_internal
test_fs_x_sendfile
test_real_ip

if [ "$FAILED" -gt 0 ]; then
  echo "$FAILED check(s) failed"
  docker logs "$PROXY" 2>&1 | tail -n 20
  exit 1
fi
echo "all checks passed"
