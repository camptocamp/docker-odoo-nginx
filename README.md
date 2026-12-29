# docker-odoo-nginx

An nginx image with a configuration set up to run in front of Odoo.

The configuration targets current Odoo versions: it proxies the websocket of
Odoo 16.0 and later and the longpolling of Odoo 15.0 and earlier, and caches the
asset bundles served from `/web/assets/` (Odoo 15.0 and later) and
`/web/content/` (earlier versions).

## Image

The image is published on the GitHub Container Registry:

```
ghcr.io/camptocamp/docker-odoo-nginx:<tag>
```

* `<version>` (e.g. `1.12.2`): a release, built from the git tag.
* `latest`: the current `master` branch.

nginx listens on port 80. The proxy cache is stored in the `/var/cache/nginx`
volume.

nginx doesn't terminate TLS: put it behind a proxy that does (Traefik, an
ingress, a load balancer). Odoo must run with `proxy_mode = True`, so that it
uses the `X-Forwarded-*` headers set by the proxies.

## Configuration

### Odoo host name

By default, nginx is configured to proxy pass on the host named "odoo".
This can be changed with the environment variable `NGX_ODOO_HOST`.

Odoo's HTTP port is always 8069.

### Odoo longpolling / websocket port

By default, nginx sends the requests to `/websocket` (Odoo 16.0 and later) and
to `/longpolling/poll` and `/longpolling/im/poll` (Odoo 15.0 and earlier) to
port 8072, the default `gevent_port` of Odoo.
This can be changed with the environment variable `NGX_ODOO_LONGPOLLING_PORT`.

### Proxy cache size

By default, the proxy cache has a keys zone of 10m.
This can be changed with the environment variable `NGX_CACHE_SIZE`.

This is the size of the shared memory zone that holds the cache keys (about
8000 keys per megabyte), not a limit on the size of the cache on disk.

The cache on disk is limited to 1g by default: past this size, nginx removes
the least recently used files.
This can be changed with the environment variable `NGX_CACHE_MAX_SIZE`.

### Resolver

By default, the `resolver` directive uses the nameserver(s) found in the
container's `/etc/resolv.conf` (the Docker embedded DNS `127.0.0.11` under
docker-compose, the cluster DNS under Kubernetes), with the option `ipv6=off`.

This can be changed with the environment variable `NGINX_RESOLVER`:

* if unset, the nameserver(s) from `/etc/resolv.conf` are used.
* if set to `NO`, no `resolver` directive is added to the configuration.
* otherwise, the provided value is used as the resolver address.

The resolver options can be changed with the environment variable
`NGINX_RESOLVER_OPTIONS`. If unset, the default value `ipv6=off` is used.
This variable is ignored when `NGINX_RESOLVER` is set to `NO`.

### Odoo PDF content

When the environment variable `NGX_ODOO_PDFCONTENT` is set to any non-empty
value, nginx disables byte-range requests on `/documents/pdf_content`
(`max_ranges 0`), so the PDF viewer downloads the whole file instead of parts
of it. This works around an error of pdf.js, which can compute wrong byte
ranges for some documents (see
https://github.com/camptocamp/docker-odoo-nginx/pull/29).

It is disabled by default.

### HTTP accesses

Custom access allow/deny can be configured using the environment variable `NGX_HTTP_ACCESS` with using a multiline content such as:

```
deny 192.168.1.1;
allow 192.168.1.0/24;
deny all;
```

### Basic authentication on extra locations

The environment variable `NGX_ODOO_EXTRA_LOCATION` adds locations that are
proxied to Odoo, and that can be protected with a login and password. Its value
must be a JSON array (with double quotes):

```
NGX_ODOO_EXTRA_LOCATION=["/products/catalog"]
```

or multiple locations:

```
NGX_ODOO_EXTRA_LOCATION=["/products/catalog","/stock/locations"]
```

To require a login and password on these locations, set the users in the
environment variable `NGX_HTPASSWD`, in the htpasswd format. Without it, the
locations are proxied without authentication.

The `htpasswd` tool generates the entries. It is in the `apache2-utils` package:

```
sudo apt-get install apache2-utils
htpasswd -nb <login> <password>
```

Set the output in `NGX_HTPASSWD`, one line per user, e.g.:

```
NGX_HTPASSWD=<login>:$apr1$<salt>$<hash>
```

### Secure cookies

The `session_id` cookie always gets the `Secure` and `SameSite=Lax` attributes.
Browsers only send it back over HTTPS (or to `localhost`), so logging in to
Odoo through plain HTTP on another host doesn't work.

To add the `Secure` attribute to all the other cookies too, set the
environment variable `NGX_ODOO_SECURE_COOKIES` to any non-empty value (e.g.
`1`; `0` enables it too).

### Real IP from proxy

When nginx is behind a proxy (such as Traefik in a Kubernetes cluster), you need to configure
which source addresses to trust for the X-Forwarded-For header. This is required for nginx
to correctly identify the client's real IP address.

This can be set with the environment variable `NGX_REAL_IP_FROM` using a single
CIDR network range (nginx doesn't start if several are given):

```
NGX_REAL_IP_FROM=10.0.0.0/8
```

For Kubernetes clusters, use the service network CIDR range. If not set, the real IP detection
is disabled and the connection source IP will be used instead. This setting is optional.

It applies to every location, so the access log and the `NGX_HTTP_ACCESS` rules
see the client's address.

See also: https://nginx.org/en/docs/http/ngx_http_realip_module.html#set_real_ip_from
