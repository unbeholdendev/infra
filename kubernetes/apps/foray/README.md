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

Flux keeps the `foray` Kustomization suspended until these are done.

1. Verify the cluster can pull the image pinned in `deployment.yaml`.
2. Set `S3_BUCKET` in `admin-env`. The S3 client uses `AWS_REGION` by default.
   Set `S3_REGION` if the bucket is in a different region from SES. Set
   `S3_ENDPOINT` if the provider needs one. Egress blocks private endpoints.
3. Use `100.64.0.2` as the host in `DATABASE_URL` to match `networkpolicy.yaml`.
4. On Giran, let PostgreSQL listen on its tailnet address and accept the
   `sotd` role from it. The production database, role and S3 bucket keep
   their `sotd` names from before the rename to foray. Apply the Headscale
   policy with `playbooks/headscale.yml` to allow `192.168.4.133/32` to reach
   `tag:giran:5432`. OpenWrt must allow that forwarded connection and preserve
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
     DATABASE_URL: postgres://<user>:<password>@<giran tailnet IP>:5432/<db>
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
7. Remove `suspend: true` from
   [`clusters/homelab/foray.yaml`](../../clusters/homelab/foray.yaml) so Flux
   deploys it.

## Egress

Web research fetches from inside the pod, so egress is limited to CoreDNS,
public IPv4 ([`internet-egress`](../../components/internet-egress/)) and TCP
5432 on Giran's tailnet IP. Private cluster, LAN and tailnet services,
including Traefik on `.200`, are blocked once the cluster
[enforces policies](../../README.md#network-policies).

## Check

```sh
flux reconcile kustomization foray --with-source
kubectl -n foray rollout status deployment/admin --timeout=5m
kubectl -n foray exec deploy/admin -- claude auth status --text
```

The last should report a subscription login. Then queue a draft from the admin
and check it completes.
