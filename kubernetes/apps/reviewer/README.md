# reviewer

The Forgejo review bot from `unbeholden/reviewer`. Forgejo reaches it inside
the cluster at `http://reviewer.reviewer.svc.cluster.local:3000/webhook`; it has
no ingress.

The image is pinned by digest to the `latest` tag that the repository's
`build` workflow pushes. Renovate opens a PR when that digest changes.

The PR under review is untrusted input. Give its Forgejo account access only to
the repositories it reviews. The [`internet-egress`](../../components/internet-egress/)
NetworkPolicy limits the pod to DNS, Traefik and the internet, once the cluster
[enforces it](../../README.md#network-policies).

The bot reviews with Codex, Claude Code and Antigravity's `agy`, in the order
of the [`models` file](#switch-models) or, without one, `REVIEW_MODELS`, falling
back to the next when one fails. Each signs in with a subscription, saved in the
`credentials` claim under `codex/`, `claude/` and `antigravity/`. These stay out
of Git. Refresh tokens rotate, so only one process may use a sign-in at a time:
stop the Deployment, and Flux with it, before touching those directories.

Codex runs its shell commands in a bubblewrap sandbox, which needs user
namespaces. The runtime's default seccomp profile blocks them, so the container
runs with `seccompProfile: Unconfined`, as the app's Docker Compose file does.
Pod Security `restricted` and `baseline` both forbid that, so the namespace
enforces `privileged`. Talos also allows no user namespaces by default, so the
worker needs [`userns.patch.yaml`](userns.patch.yaml). Other pods keep the
default seccomp profile, which still blocks them. Without both, Codex reviews
from the diff alone.

## Prepare the node

With the working `TALOSCONFIG`:

```sh
talosctl --nodes 192.168.4.133 patch mc --patch @kubernetes/apps/reviewer/userns.patch.yaml
talosctl --nodes 192.168.4.133 read /proc/sys/user/max_user_namespaces
kubectl -n reviewer exec deploy/reviewer -- sh -c 'cd /tmp && PATH=$PATH:/app/node_modules/.bin CODEX_HOME=/app/credentials/codex codex sandbox -- echo ok'
```

The last command prints `ok`. Keep the patch in the worker's machine
configuration when reprovisioning.

## Credentials

`env.sops.yaml` holds the bot account's token and the webhook secret. Change
them with `sops edit kubernetes/apps/reviewer/env.sops.yaml`:

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: reviewer-env
type: Opaque
stringData:
  FORGEJO_TOKEN: <bot token>
  WEBHOOK_SECRET: <webhook secret>
```

## Switch models

An optional `models` file on the `credentials` claim overrides `REVIEW_MODELS`
from the next review or reply, with no restart. List only CLIs that are already
[signed in](#login):

```sh
kubectl -n reviewer exec deploy/reviewer -- sh -c 'echo claude/claude-opus-5-5,codex/gpt-6.2-sol > /app/credentials/models'
```

Running jobs keep their list. If the file is invalid, the bot logs why and uses
`REVIEW_MODELS`. To go back to `REVIEW_MODELS`:

```sh
kubectl -n reviewer exec deploy/reviewer -- rm /app/credentials/models
```

## Login

To check the sign-ins, or sign in again:

1. Stop the bot, and Flux so it doesn't restore the replica:
   ```sh
   flux suspend kustomization reviewer
   kubectl -n reviewer scale deploy/reviewer --replicas=0
   kubectl -n reviewer wait --for=delete pod -l app.kubernetes.io/name=reviewer --timeout=120s
   ```
   Go on only once the wait succeeds.
2. Start a helper pod on the claim:
   ```sh
   IMAGE=$(kubectl -n reviewer get deploy reviewer -o jsonpath='{.spec.template.spec.containers[0].image}')
   kubectl -n reviewer run creds --restart=Never --image="$IMAGE" --overrides='{"spec":{"securityContext":{"runAsNonRoot":true,"runAsUser":1000,"runAsGroup":1000,"fsGroup":1000,"seccompProfile":{"type":"RuntimeDefault"}},"containers":[{"name":"creds","image":"'"$IMAGE"'","command":["sleep","1800"],"env":[{"name":"FORGEJO_URL","value":"https://git.home.unbeholden.dev"}],"envFrom":[{"secretRef":{"name":"reviewer-env"}}],"securityContext":{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]}},"volumeMounts":[{"name":"credentials","mountPath":"/app/credentials"}]}],"volumes":[{"name":"credentials","persistentVolumeClaim":{"claimName":"credentials"}}]}}'
   kubectl -n reviewer wait --for=condition=Ready pod/creds
   ```
3. Check each CLI in the `models` file, or in `REVIEW_MODELS` without one, and
   sign in where needed. It makes no model request:
   ```sh
   kubectl -n reviewer exec -it creds -- bun src/login.ts
   kubectl -n reviewer delete pod creds
   ```
   - Codex: `codex login --device-auth` prints a URL and a code. Device code
     sign-in must be allowed in the ChatGPT security settings.
   - Claude Code: `claude auth login --claudeai` prints a URL. Sign in and
     paste the code back.
   - Antigravity: `agy` prints a Google sign-in URL. Sign in and paste the code
     back.

   To force a new sign-in, remove that CLI's directory first, for example
   `kubectl -n reviewer exec creds -- rm -r /app/credentials/codex`.
4. Resume Flux, which scales the bot back to one:
   ```sh
   flux resume kustomization reviewer
   kubectl -n reviewer rollout status deploy/reviewer
   ```
