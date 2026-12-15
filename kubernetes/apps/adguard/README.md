# AdGuard Home

AdGuard Home answers DNS on `192.168.4.200:53`, sharing the Traefik address
like Forgejo's SSH, and serves its UI at `https://adguard.home.unbeholden.dev`.
It moved off the router, which ran out of memory running it beside Tailscale.

Clients still ask the router. dnsmasq forwards to AdGuard and falls back to
Quad9 when the cluster does not answer, so a cluster outage stops ad blocking
and the `home.unbeholden.dev` rewrites, not the internet. AdGuard therefore
sees one client, the router: keep `ratelimit: 0`.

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

Once the tests pass, on the router:

```sh
/etc/init.d/adguardhome stop
/etc/init.d/adguardhome disable
uci delete dhcp.@dnsmasq[0].port
uci set dhcp.@dnsmasq[0].noresolv='1'
uci set dhcp.@dnsmasq[0].strictorder='1'
uci add_list dhcp.@dnsmasq[0].server='192.168.4.200'
uci add_list dhcp.@dnsmasq[0].server='9.9.9.9'
uci commit dhcp
/etc/init.d/dnsmasq restart
```

`rebind_protection` must stay `0`, or dnsmasq drops the rewrites to private
addresses. Tailnet DNS stays on `100.64.0.1`, now answered by dnsmasq.

Test the fallback with `kubectl -n adguard scale deployment/adguard --replicas=0`,
then `nslookup example.com 192.168.1.1`, and scale back to 1.
