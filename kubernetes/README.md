# Homelab Kubernetes

Flux watches `clusters/homelab` on `main`. Its root Kustomization includes Flux
itself and reconciliation objects for workloads and infrastructure. Homepage's
resources live in `apps/homepage` and reconcile separately, with readiness checks.

For daily checks, logs, container shells and terms, see the
[Talos + Kubernetes cheat sheet](CHEATSHEET.md).

## Secrets

[SOPS with age](SECRETS.md) keeps Secret values encrypted in Git. Create the
private decryption Secret on the laptop before merging the Flux configuration.
The public recipient is tracked; the private identity is backed up in
Vaultwarden, without giving the cluster access to Vaultwarden.

## Network policies

The last recorded cluster check found Talos Flannel running without
`kube-network-policies`. See [the Talos rollout steps](../opentofu/dion/#enforce-network-policies)
to enable enforcement. This also activates Flux's ingress policies in
`flux-system`.

[`internet-egress`](components/internet-egress/) allows CoreDNS on TCP and
UDP 53 and IPv4 destinations outside the listed private, tailnet and
link-local ranges. [`traefik-egress`](components/traefik-egress/) adds Traefik
HTTPS on TCP 8443, which covers every HTTPS route on that listener. Reviewer and
Renovate use both; foray uses only `internet-egress`. On Talos 1.14, the bundled
policy agent evaluates traffic after Service DNAT, so the selectors match the
CoreDNS and Traefik pods behind the DNS Service and `192.168.4.200:443`.
NetworkPolicy cannot restrict the internet rule by hostname.

## MetalLB

[`infrastructure/metallb`](infrastructure/metallb/) installs MetalLB and reserves
`192.168.4.200` for the proxy LoadBalancer Service. The controllers must be
ready before Flux applies the pool configuration. See that directory's README
for prerequisites and verification.

## Local storage

[`infrastructure/local-path-provisioner`](infrastructure/local-path-provisioner/)
provides the `local-path` StorageClass on the worker. App data belongs on it,
not on PVs pointing at a Talos user volume root, which Talos resets to root
ownership. See its README for why and for node preparation.

## Traefik

[`infrastructure/traefik`](infrastructure/traefik/) serves
`https://dashboard.home.unbeholden.dev` on `192.168.4.200:443` and redirects
HTTP to HTTPS. See its README for TLS tests from LAN and Tailscale. AdGuard's
exact dashboard rewrite points to `.200`; the wildcard stays unchanged.

## Certificates

[`infrastructure/cert-manager`](infrastructure/cert-manager/) installs
cert-manager, the community Spaceship DNS-01 webhook and Let's Encrypt staging
and production issuers. Traefik requests one `*.home.unbeholden.dev` certificate
using the encrypted Spaceship credentials and serves it for every HTTPS route.
See its README for verification and cleanup.

## Monitoring

[`apps/monitoring`](apps/monitoring/) runs Prometheus and Grafana at
`https://grafana.home.unbeholden.dev`. See its README for targets and setup.

## Homepage

Homepage v2.7.0 runs as one non-root pod with no Kubernetes API token, discovery
permissions, mounted secrets or persistent storage. Its Service stays ClusterIP;
a Traefik Ingress provides hostname-based HTTPS access through the proxy.
The pod should schedule on the worker while the control-plane taint remains.

Edit `apps/homepage/config/services.yaml` for links and `settings.yaml` for page
settings. Kustomize generates a versioned ConfigMap; config changes update the
Deployment's volume reference and roll the pod. All expected config files are
provided, mounted read-only, and logs go to stdout instead of a writable config
volume. No container socket or Kubernetes discovery integration is enabled.

Flux deploys merges automatically. For status and optional local access, run
these on the laptop:

```sh
nix shell nixpkgs#fluxcd --command flux get kustomizations
kubectl -n homepage get pods -o wide
kubectl -n homepage port-forward service/homepage 3000:3000
```

Leave the last command running and open <http://localhost:3000>. Port forwarding
binds to localhost by default; do not add `--address 0.0.0.0`. Stop it with Ctrl+C.
If the Deployment is still starting, wait for its pod to become Ready first.

`HOMEPAGE_ALLOWED_HOSTS` includes the pod IP for probes and the planned
`dashboard.home.unbeholden.dev` hostname. Homepage also allows `localhost:3000`
and `127.0.0.1:3000` by default. This check is not authentication. HTTPS encrypts
traffic but does not authenticate users.
The starter page contains links only, with no widget credentials or application
authentication.

For failures, inspect `kubectl -n homepage describe pod` and `kubectl -n homepage
logs deployment/homepage`. A Flux Kustomization may
remain unhealthy until the Deployment is ready.

## Forgejo

[`apps/forgejo`](apps/forgejo/) runs Forgejo at `git.home.unbeholden.dev` on
`.200`, with HTTPS and SSH on port 222, and Flux fetches this repository from
it. Its README covers storage, backups and restores.

## ntfy

[`apps/ntfy`](apps/ntfy/) runs ntfy with accounts and tokens declared in a SOPS
Secret, at `ntfy.unbeholden.dev` on `.200` with its own certificate. Its README
covers storage, publisher tokens and Giran's public route.

## Radicale

[`apps/radicale`](apps/radicale/) runs Radicale at `cal.home.unbeholden.dev`
on `.200`, with its htpasswd file in a SOPS Secret. Its README covers users,
deployment and manual backups.

## Postiz

[`apps/postiz`](apps/postiz/) runs Postiz with Temporal, Redis and its own
Postgres at `postiz.home.unbeholden.dev` on the private Traefik listener. Its
README covers secrets, media and backups.

## Umami

[`apps/umami`](apps/umami/) runs Umami and its own Postgres at
`umami.home.unbeholden.dev` on `.200`. Sites on Giran proxy its tracker. Its
README covers backups and restores.

## Vaultwarden

[`apps/vaultwarden`](apps/vaultwarden/) runs Vaultwarden at
`vw.home.unbeholden.dev` on `.200`, with signups off. Its README covers
users, backups and restores.

## foray

[`apps/foray`](apps/foray/) runs the foray admin and pipeline worker at
`foray.home.unbeholden.dev` on `.200`, against PostgreSQL on Giran over the
tailnet. Its README lists the steps before the first deploy.

## Renovate

[`apps/renovate`](apps/renovate/) runs daily and opens dependency update PRs on
selected `unbeholden` repositories. Its README covers selection, credentials and
manual runs.

## References

Checked against the current official documentation and v2.7.0 source:

- [Kubernetes installation](https://gethomepage.dev/installation/k8s/)
- [Allowed hosts and authentication](https://gethomepage.dev/installation/)
- [Homepage v2.7.0](https://github.com/gethomepage/homepage/releases/tag/v2.7.0)
- [Console-only logging](https://github.com/gethomepage/homepage/blob/v2.7.0/src/utils/logger.js)
- [Flux Kustomizations](https://fluxcd.io/flux/components/kustomize/kustomizations/)

The upstream Kubernetes example includes discovery RBAC, a ServiceAccount token,
and an Ingress. Discovery permissions are omitted because this deployment only
serves static links. The Ingress explicitly selects Traefik, and the mutable
`latest` image tag is replaced with a release pin.
