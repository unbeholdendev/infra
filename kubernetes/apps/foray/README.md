# foray

The foray admin panel at `https://foray.home.unbeholden.dev`, on the private
Traefik listener at `192.168.4.200`. LAN and tailnet clients reach it; it has
no public route and no login of its own (foray ADR 0002). The same process
works the pipeline queues: drafting, proposing, link checks and image
preparation.
The web app and PostgreSQL run on Giran.

The image is `git.home.unbeholden.dev/unbeholden/foray-admin`, built by foray's
`admin image` workflow. Run one replica: `Recreate` stops the old pod before
the new one takes queue jobs.

Readiness waits on `GET /api/health` (foray#172). Until the admin serves it, the
pod never becomes Ready and Flux's `foray` Kustomization stays not-ready, though
the queues still run.

## Before the first deploy

1. Verify the cluster can pull the image pinned in `deployment.yaml`.
2. Set `S3_BUCKET` in `admin-env`. The S3 client uses `AWS_REGION` by default.
   Set `S3_REGION` if the bucket is in a different region from SES. Set
   `S3_ENDPOINT` if the provider needs one. Egress blocks private endpoints.
3. Use `100.64.0.2:15432` in `DATABASE_URL` with the Foray database credentials
   from Dokploy.
4. On Giran, publish the Foray database on port `15432` and block that port
   on the public interfaces. Apply the Headscale policy with
   `playbooks/headscale.yml` to allow `192.168.4.133/32` to reach
   `tag:giran:15432`. OpenWrt must allow that forwarded connection and preserve
   the worker's source IP. Giran must accept the advertised `192.168.4.0/24`
   route for replies.
5. On a trusted machine logged in to the Claude subscription, run
   `claude setup-token`. Never use an Anthropic API key.
6. Fill the Secret with `sops edit kubernetes/apps/foray/env.sops.yaml`:

   ```yaml
   apiVersion: v1
   kind: Secret
   metadata:
     name: admin-env
   type: Opaque
   stringData:
     DATABASE_URL: postgres://<user>:<password>@100.64.0.2:15432/foray
     CLAUDE_CODE_OAUTH_TOKEN: <token from claude setup-token>
     S3_ACCESS_KEY_ID: <key with write access under spotlight-images/>
     S3_SECRET_ACCESS_KEY: <its secret>
     AWS_REGION: <SES region>
     AWS_ACCESS_KEY_ID: <IAM access key ID for SES>
     AWS_SECRET_ACCESS_KEY: <IAM secret access key for SES>
     EMAIL_FROM: <address on the verified SES domain>
     OWNER_EMAIL: <recipient for edition gap alerts>
     ADMIN_URL: https://foray.home.unbeholden.dev
   ```

   The token lasts a year. Renew it with `claude setup-token`.
   The admin sends the daily digest and edition gap alerts through SES.
   Grant its AWS credentials `ses:SendEmail` and leave `SES_ENDPOINT` unset in
   production. The S3 credentials above are for image storage.

## Egress

Once the cluster [enforces policies](../../README.md#network-policies), the
admin can reach CoreDNS, public IPv4
([`internet-egress`](../../components/internet-egress/)), Giran's tailnet IP on
TCP 15432 and Postiz pods in the `postiz` namespace on TCP 5000. Other private
destinations, including Traefik on `.200`, are blocked.

## Postiz

Leave all three Postiz settings unset until you have the organisation's API
key and have chosen the target channels. Then set all three together in
`admin-env` with `sops edit kubernetes/apps/foray/env.sops.yaml`.

- `POSTIZ_API_URL` is `http://postiz.postiz.svc.cluster.local:5000/api/public/v1`.
- `POSTIZ_API_KEY` is the raw Postiz organisation secret.
- `POSTIZ_CHANNELS` is a JSON array of explicit targets. Each object requires
  `id` and can include `settings` and `attachImage`.

## Check

```sh
flux reconcile kustomization foray --with-source
kubectl -n foray rollout status deployment/admin --timeout=5m
kubectl -n foray exec deploy/admin -- claude auth status --text
```

The last should report a subscription login. Then queue a draft from the admin
and check it completes.
