# HISTORY

## Unrelease

# 1.13.0 (2026-12-29)

* `NGX_REAL_IP_FROM`: apply to every location, not only `/`
* verify the checksum of the confd binary downloaded at build time
* Smoke test the image before publishing it, and also publish `pr-<number>`
  images for pull requests
* Send the same `Host`, `X-Forwarded-Host`, `X-Forwarded-For` and
  `X-Real-IP` to Odoo from every location: `X-Forwarded-For` was misspelled
  on all but `/`, `/` sent the upstream address as `Host`, and `/websocket`
  sent none of them
* Send `Strict-Transport-Security` on the pages served by `location /`
  (Odoo's HTML pages and RPC calls), not only on static and cached files
* `/fs_x_sendfile/`: cache the files Odoo serves as public and immutable
* `NGX_CACHE_MAX_SIZE`: limit the size of the cache on disk, 1g by default

# 1.12.2 (2026-12-29)

* `/fs_x_sendfile/`: serve the `Content-Type`, `Content-Disposition`,
  `Cache-Control` and `Expires` of Odoo, not the ones of the storage
* `/fs_x_sendfile/`: keep the `X-Content-Type-Options` and
  `Content-Security-Policy` of Odoo
* `/fs_x_sendfile/`: answer storage errors with a 404 or 502 that can't be
  cached, instead of an error body served as the file
* `/fs_x_sendfile/`: verify the storage's TLS certificate
* cache the asset bundles of Odoo 15.0 and later, served from `/web/assets/`
* include the hostname in the key of the cached responses
* send `Vary: Accept-Encoding` with the responses that can be gzipped

# 1.12.1 (2026-10-23)

* fix x-forwarded for (wrong protocol was being used)

# 1.12.0 (2026-09-14)

* Use `127.0.0.1` instead of `localhost` for the `proxy_pass` upstream when
  `NGX_ODOO_HOST=localhost`, to avoid a failed IPv6 connection attempt on
  every request
* Fix `x-forwarded-for`
* Add support for `fs_attachment_s3` / `fs_attachment_azure`
* Add a `resolver` directive, defaulting to the container's nameservers
  (`/etc/resolv.conf`), configurable via `NGINX_RESOLVER` and
  `NGINX_RESOLVER_OPTIONS` environment variables
* Bump base image to 1.31.5-trixie

## 1.11.0 (2026-07-10)

* update nginx image
* update Debian version (bookworm -> trixie)
* update secure cookie implementation


## 1.10.1

* Increase ressources and limit

## 1.10.0

* Bump base to fix remote execution bug
* Use github action for build
* Remove curl from pacakges

## 1.9.2

* Fix cache size for header, increased for new odoo images

## 1.9.1

* fix websocket for v16

## 1.9.0

* Switch from alpine to debian bookworn
* Change directory for base config
* Add cache size parameter
* Add pdfcontent parameter (see README.md)

## 1.8.3

* Fix json logs

## 1.8.2

* Fix longpolling env get

## 1.8.1

* add configurable longpolling port (default: 8072)

## 1.8.0

* add websock location for odoo 16.0

## 1.6.0

* Mute healthcheck query logging

## 1.5.0

* Switch to alpine as base image
* Fix empty responses sent by nginx which caches a 304 response with 0 bytes
  from the backend instead of the last 200 response.

## 1.4.0

* Output the following log keys with numeric values: response, bytes,
  time_request, time_backend_connect, time_backend_response

## 1.3.0

* Change log keys to match apache's keys

The goal is to have the same keys for Apache and Nginx so we can have
similar logstash configuration and kibana boards.
All the keys share the Apache's ones but the "time_*" which are the same
than the HAproxy's ones, because we don't have them in Apache.


## 1.2.3

Upgrade!

1.2.0-1.2.2 were all subjects to issues with the cache.

This version fixes an issue in 1.2.2 with attachments, which could not be
downloaded due to the cookie not being passed through /web/content.

It also fixes an error when getting /website/translations, this endpoint is not
cached anymore.


## 1.2.2

Upgrade!

* Fix a severe issue with cache and Set-Cookie. Odoo returns static
  files with a Set-Cookie header. Nginx was caching this header and
  returning it to the clients which led to user sessions swaps.

  The new configuration ignore this header.

* Reduce data passing between odoo and nginx by letting odoo know the client
  header "If-None-Match" so it can return a 304 when the content didn't change

## 1.2.1

* Avoid unwanted 404 when requesting cached resources
* Add ability to bypass cache with `Cache-Control` header

## 1.2.0

* Fix and optimize static files caching
* Optimize request buffering
* Change logs format to JSON

## 1.1.0

* Add `NGX_ODOO_HOST` to change the hostname of the proxypass

## 1.0.0

Initial release

* Odoo configuration for http with longpolling and caching of /web/static
* Customizable http accesses
