# Umami

Umami serves `https://umami.home.unbeholden.dev` on the private Traefik
listener at `192.168.4.200`, using the wildcard certificate. Sites on Giran
proxy only `/u/script.js` and `/u/api/send` to it over the tailnet and pass the
visitor's address in the payload or `True-Client-IP`. Do not load the tracker
from this name in a browser: visitors cannot reach it.

Postgres runs as its own Deployment in the namespace, on the `postgres` claim
from the `local-path` StorageClass on `talos-worker-01`. The SOPS Secret
`secret.sops.yaml` holds the database password, the matching `DATABASE_URL`
and `APP_SECRET`. Umami applies its database migrations on start.

## Backups

[K8up](../../infrastructure/k8up/) backs up Umami nightly at 01:00 UTC. The
Postgres pod annotation runs `pg_dump -Fc` and streams it into the restic
repository `umami`; the claim itself is excluded. To fetch the latest, set up
restic as in [Read a repository](../../infrastructure/k8up/README.md#read-a-repository)
with `repo=umami`:

```sh
restic dump latest /umami-postgres.dump > umami.dump
```

To restore a dump, load it into an empty database with Umami stopped. Suspend
the root Kustomization first so it cannot undo Umami's suspension mid-restore:

```sh
flux suspend kustomization flux-system
flux suspend kustomization umami
kubectl -n umami scale deployment/umami --replicas=0
kubectl -n umami wait --for=delete pod -l app.kubernetes.io/name=umami --timeout=2m
kubectl -n umami exec deploy/postgres -- psql -U umami -d postgres -c 'DROP DATABASE umami WITH (FORCE)' -c 'CREATE DATABASE umami'
kubectl -n umami exec -i deploy/postgres -- pg_restore -U umami -d umami --no-owner --exit-on-error < umami.dump
flux resume kustomization umami
flux resume kustomization flux-system
kubectl -n umami rollout status deployment/umami --timeout=5m
```

## Deploy and test

```sh
flux reconcile kustomization flux-system --with-source
kubectl -n umami rollout status deployment/postgres deployment/umami --timeout=5m
curl --fail https://umami.home.unbeholden.dev/api/heartbeat
```
