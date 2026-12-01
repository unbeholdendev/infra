# Traefik HTTPS routing

Traefik chart 42.4.3 runs one non-root proxy pod in a restricted namespace.
MetalLB assigns `192.168.4.200` to its LoadBalancer Service, exposing TCP 80 and
443. HTTP redirects permanently to HTTPS for all routes on this proxy. No host
networking, host ports, allocated NodePorts, persistent volume or Traefik ACME
resolver is configured. The management dashboard is disabled and the API is
not exposed. The `private-ingress` MetalLB sharing key and explicit `Cluster`
traffic policy let Forgejo's separate SSH Service share `.200` on TCP 222.
Traefik still handles only HTTP/HTTPS; see [Forgejo](../../apps/forgejo/).

The standard Kubernetes Ingress API selects the `traefik` class and `websecure`
entrypoint. The entrypoint enables TLS, and the default `TLSStore` serves
`traefik/home-wildcard-tls`, issued and renewed by
[cert-manager](../cert-manager/), so an Ingress needs no TLS section. Traefik
terminates TLS and forwards HTTP to the app's private ClusterIP Service. The CRD
provider and the chart's CRDs exist only for that `TLSStore`; routes stay on
Ingress, with no IngressRoutes or Gateway API.

Flux waits for `metallb-config` and the certificate issuers before installing
Traefik, and apps wait until the wildcard is Ready. Existing pod and port-forward
access remains available while dependencies become ready. A proxy rollout or the
separate Helm/Ingress reconciliations may briefly interrupt routing.

The Service's `Cluster` traffic policy rewrites every client's address to a
node or pod-network address. `websecure` therefore trusts `X-Forwarded-*` from
the node IPs and the pod network, so apps behind Giran, such as ntfy, see the
visitor's address that Giran sets. Internet clients cannot forge it, because
Giran overwrites the header. LAN and tailnet clients can supply their own.

To trust only Giran, Traefik must see a stable peer IP exclusive to Giran's
proxy. This requires a source-preserving route through the tailnet subnet
router and a working return route. Trusting the router's SNAT address would
trust other clients using that router. The current MetalLB Services select
different pods, so switching either to `Local` makes them ineligible to
share the VIP.

One option is a separate HTTPS VIP using `Local`, with Forgejo SSH staying on
`.200:222`. This requires a Headscale grant for the new VIP on TCP 443 and a
Giran Dokploy upstream change that preserves Host, TLS server name and header
sanitisation. Verify the peer IP at Traefik and visitor attribution before
changing the trusted CIDRs.

## Verify after merge

Flux detects the merge automatically. On the laptop:

```sh
nix shell nixpkgs#fluxcd --command flux get kustomizations
kubectl -n traefik get helmrelease,pods,service
kubectl -n traefik get certificate,tlsstore
curl --noproxy '*' --fail --show-error --connect-timeout 5 --max-time 15 --resolve dashboard.home.unbeholden.dev:443:192.168.4.200 -I https://dashboard.home.unbeholden.dev/
curl --noproxy '*' --show-error --connect-timeout 5 --max-time 15 --resolve dashboard.home.unbeholden.dev:80:192.168.4.200 -I http://dashboard.home.unbeholden.dev/
```

Expect the release/pod and certificate Ready, the Service EXTERNAL-IP
`192.168.4.200` with ports 80 and 443, HTTPS returning 200 with successful
certificate validation, and HTTP returning a permanent redirect to
`https://dashboard.home.unbeholden.dev/`. Do not use `-k`: the trusted certificate
is part of the test. The Service EXTERNAL-IP means an address outside the
cluster network, not a public internet address.

`--resolve` bypasses DNS while preserving the HTTP Host and TLS server name.
Then test normal DNS access, from both LAN and Tailscale:

```sh
curl --noproxy '*' --fail --show-error --connect-timeout 5 --max-time 15 -I https://dashboard.home.unbeholden.dev/
```

Open <https://dashboard.home.unbeholden.dev> in a browser. The exact AdGuard
rewrite already points to `.200`; leave the wildcard rewrite unchanged.
HTTPS is encryption, not application authentication: keep
the service private through LAN/Tailscale routing and firewall policy. No WAN
forwarding is needed or created. Sensitive widgets or authentication need a
separate review.

If the address is assigned but connections time out, check the routed/firewall
path for TCP 443. An HTTP 404 suggests an Ingress hostname/entrypoint mismatch.
A self-signed `TRAEFIK DEFAULT CERT` suggests the TLS Secret is missing or not
loaded; do not bypass validation.
If HTTP redirects but HTTPS fails, use the checks above before changing DNS.

## References

- [Chart 42.4.3 values](https://github.com/traefik/traefik-helm-chart/blob/v42.4.3/traefik/values.yaml)
- [Kubernetes Ingress routing](https://doc.traefik.io/traefik/reference/routing-configuration/kubernetes/ingress/)
- [Entrypoint redirection](https://doc.traefik.io/traefik/reference/install-configuration/entrypoints/#redirection)
- [Ingress provider](https://doc.traefik.io/traefik/reference/install-configuration/providers/kubernetes/kubernetes-ingress/)
- [MetalLB address selection](https://metallb.io/usage/)
