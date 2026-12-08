# Postiz

Postiz is available at `https://postiz.home.unbeholden.dev` on the private
Traefik listener at `192.168.4.200`. It uses the existing AdGuard wildcard
rewrite and Traefik wildcard certificate.

Registration closes after the first account, which owns the organisation.

## Components

- `postiz`: the app image runs nginx, the frontend, backend and orchestrator
  under pm2, as root, so the namespace is baseline rather than restricted. It
  applies its database schema on start.
- `postgres`: one instance holding `postiz`, `temporal` and
  `temporal_visibility`.
- `temporal`: a single Temporal server using that Postgres for persistence and
  visibility. Its init container creates and migrates both Temporal databases
  on every start. Postiz's init container creates the `default` namespace, and
  Postiz registers its own search attributes.
- `redis`: cache only, with no persistence.

Pin the Temporal server and admin-tools images to the same version.

## Secret

Create `secret.sops.yaml` with `sops edit kubernetes/apps/postiz/secret.sops.yaml`.
The Postiz container loads every key as an environment variable:

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: postiz
type: Opaque
stringData:
  POSTGRES_PASSWORD: <password>
  DATABASE_URL: postgresql://postiz:<password>@postgres:5432/postiz
  JWT_SECRET: <long random string>
  ENCRYPTION_KEY: <openssl rand -base64 32>
  X_API_KEY: <key>
  X_API_SECRET: <secret>
  REDDIT_CLIENT_ID: <id>
  REDDIT_CLIENT_SECRET: <secret>
  FACEBOOK_APP_ID: <id>
  FACEBOOK_APP_SECRET: <secret>
```

`ENCRYPTION_KEY` encrypts channel tokens in the database; losing it means
reconnecting every channel. Changing `JWT_SECRET` signs everyone out. Instagram
via a Facebook Page uses the Facebook app. Roll the pod after a change:
`kubectl -n postiz rollout restart deployment/postiz`.

Each provider's OAuth redirect URI is
`https://postiz.home.unbeholden.dev/integrations/social/<provider>`, for example
`.../x`, `.../reddit`, `.../facebook` and `.../instagram`.

## Media for Instagram and Facebook

Meta fetches media at publish time. For API posts, use Foray S3 media URLs
that Meta can fetch. Local uploads stay on the LAN, so Meta cannot fetch
them in this setup.

## Backups

[K8up](../../infrastructure/k8up/) backs up nightly at 01:00 UTC into the
restic repository `postiz`. The Postgres pod streams `pg_dumpall` of all three
databases as `/postiz-postgres.sql`; the `uploads` claim is backed up as files.
Redis holds nothing to keep.

To restore, start from an empty `postgres` claim with Postiz and Temporal
stopped. Set up restic as in
[Read a repository](../../infrastructure/k8up/README.md#read-a-repository)
with `repo=postiz`. Suspend the root Kustomization first so it cannot undo
the suspension:

```sh
flux suspend kustomization flux-system
flux suspend kustomization postiz
kubectl -n postiz scale deployment/postiz deployment/temporal --replicas=0
restic dump latest /postiz-postgres.sql > postiz.sql
kubectl -n postiz exec -i deploy/postgres -- psql -U postiz -d postgres < postiz.sql
flux resume kustomization postiz
flux resume kustomization flux-system
```

`pg_dumpall` recreates the `postiz` role and database, which already exist on
a fresh instance; those two errors are expected. Restore uploads with
`restic restore` into the claim through a temporary pod.

## Deploy and test

```sh
flux reconcile kustomization flux-system --with-source
kubectl -n postiz rollout status deployment/postgres deployment/redis deployment/temporal deployment/postiz --timeout=10m
curl --fail -o /dev/null https://postiz.home.unbeholden.dev/
```

From outside the private network, verify that the site and `/uploads/` are unreachable.
