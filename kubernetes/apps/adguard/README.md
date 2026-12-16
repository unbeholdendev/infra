# AdGuard Home

AdGuard Home answers DNS on `192.168.4.200:53`, sharing the Traefik address
like Forgejo's SSH, and serves its UI at `https://adguard.home.unbeholden.dev`.
It moved off the router, which ran out of memory running it beside Tailscale.

AdGuard and the router's fallback both use Quad9 and Cloudflare's malware
filtering resolvers over DNS-over-HTTPS. Keep both upstreams filtering: AdGuard
balances queries between them, so mixing in an unfiltered one blocks malware
only some of the time.

Clients still ask the router. dnsmasq forwards to AdGuard and falls back to
the same resolvers when the cluster does not answer, so a cluster outage stops
ad blocking and the `home.unbeholden.dev` rewrites, not the internet. AdGuard
therefore sees one client, the router: keep `ratelimit: 0`.

## Configuration

`AdGuardHome.yaml` is the whole configuration apart from the login. An init
container joins it with `users.yaml` from the `adguard-users` Secret on every
start, so changes made in the UI last only until the pod restarts. Change the
file instead. Query log, statistics and filter downloads sit in an `emptyDir`
and are lost on restart.

`users.sops.yaml` holds the `users:` block, `name` and bcrypt `password`, as
the router's `/etc/adguardhome/adguardhome.yaml` had it:

```sh
sops edit kubernetes/apps/adguard/users.sops.yaml
```

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: adguard-users
stringData:
  users.yaml: |
    users:
      - name: root
        password: <bcrypt hash>
```

## Deploy and test

```sh
flux reconcile kustomization flux-system --with-source
kubectl -n adguard rollout status deployment/adguard --timeout=5m
dig @192.168.4.200 example.com +short
dig @192.168.4.200 doubleclick.net +short
dig @192.168.4.200 dashboard.home.unbeholden.dev +short
```

Expect an address, `0.0.0.0`, then `192.168.4.200`.

## Router

dnsmasq speaks only plain DNS, so the fallback goes through `https-dns-proxy`,
which listens on `127.0.0.1:5053` (Quad9) and `127.0.0.1:5054` (Cloudflare).
Its defaults are Google and unfiltered Cloudflare, so set both. Once the tests
pass, install `https-dns-proxy` on the router, then:

```sh
/etc/init.d/adguardhome stop
/etc/init.d/adguardhome disable
uci set https-dns-proxy.@https-dns-proxy[0].resolver_url='https://dns.quad9.net/dns-query'
uci set https-dns-proxy.@https-dns-proxy[0].bootstrap_dns='9.9.9.9,149.112.112.112'
uci set https-dns-proxy.@https-dns-proxy[0].listen_port='5053'
uci set https-dns-proxy.@https-dns-proxy[1].resolver_url='https://security.cloudflare-dns.com/dns-query'
uci set https-dns-proxy.@https-dns-proxy[1].bootstrap_dns='1.1.1.2,1.0.0.2'
uci set https-dns-proxy.@https-dns-proxy[1].listen_port='5054'
uci set https-dns-proxy.config.dnsmasq_config_update='-'
uci commit https-dns-proxy
uci delete dhcp.@dnsmasq[0].port
uci set dhcp.@dnsmasq[0].localservice='0'
uci set dhcp.@dnsmasq[0].noresolv='1'
uci set dhcp.@dnsmasq[0].strictorder='1'
uci add_list dhcp.@dnsmasq[0].server='192.168.4.200'
uci add_list dhcp.@dnsmasq[0].server='127.0.0.1#5053'
uci add_list dhcp.@dnsmasq[0].server='127.0.0.1#5054'
uci commit dhcp
/etc/init.d/https-dns-proxy restart
/etc/init.d/dnsmasq restart
```

`dnsmasq_config_update='-'` stops `https-dns-proxy` replacing the server list
with itself on start, which would bypass AdGuard. `strictorder` keeps AdGuard
first; without it dnsmasq sends queries to whichever server answers fastest.
`rebind_protection` must stay `0`, or dnsmasq drops the rewrites to private
addresses. `localservice='0'` lets dnsmasq answer Tailnet DNS on `100.64.0.1`:
`tailscale0` holds a `/32` address, so OpenWrt's default `--local-service`
drops queries from other `100.64.0.x` peers; the WAN firewall zone still blocks
external port 53.

Test the fallback with `kubectl -n adguard scale deployment/adguard --replicas=0`,
then `nslookup example.com 192.168.1.1`, and scale back to 1. Each lookup waits
for AdGuard to time out before the fallback answers.
