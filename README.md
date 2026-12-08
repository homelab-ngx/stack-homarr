# stack-homarr

[Homarr](https://homarr.dev), a dashboard of boards with apps and
widgets, as a stack for
[homelab-ngx](https://github.com/homelab-ngx/homelab-ngx). It runs
Homarr 2.16.0 and keeps its boards, apps, integrations, users and
settings in SQLite.

nixpkgs has no package or module for Homarr. The stack runs Homarr's own
image (`ghcr.io/homarr-labs/homarr`, pinned by digest in `stack.nix`)
under podman inside the stack, so it asks for the containers grant. The
image runs nginx on port 7575, Homarr's Next.js server behind it, and a
Redis of its own.

## Getting started

1. Add the stack: `homelab stacks add github:homelab-ngx/stack-homarr`,
   or Add stack on the dashboard's Stacks page.
2. To sign in through your OIDC provider, set its variables now (see
   below). You can also add them later.
3. Approve the grants and start the stack. The first start downloads the
   image, about 690 MB on disk, so the stack needs to reach the
   internet.
4. Open `https://homarr.<your domain>`. Homarr starts with its setup
   pages. The first visitor makes the administrator account, with a user
   name and a password, then picks the language, theme and first board.

Homarr's setup also asks whether to share anonymous usage data with the
Homarr project. It is on by default, and Homarr sends one report at its
first start, before the setup asks. Turn it off under Settings, Analytics.

## Who can open it

Homarr can't run without an account: the setup always makes the
administrator. After that, a visitor who is not signed in sees the login
page until a board is public.

To show a board to everyone who can reach `https://homarr.<your domain>`,
open the board's settings and use Make public under Danger zone. The
board the setup made is the home board, so visitors then see it at `/`
without signing in. They can't edit it: changes to boards, apps and
integrations need a signed-in account with the right permissions.

A widget on a public board shows its data to every visitor, such as
Sonarr's calendar or a download queue. The API keys stay on the server.

## Sign in through your OIDC provider

Homarr's own accounts keep working beside it.

1. In your provider, add a confidential client, with a secret, and the
   redirect URL `https://homarr.<your domain>/api/auth/callback/oidc`.
2. Homarr asks for the scopes `openid email profile groups`. The stack
   has it read the user from the provider's userinfo endpoint. The user
   name is the `preferred_username` claim, or `name` when
   `preferred_username` is an email address. The `groups` claim puts the
   user in the Homarr groups with the same names.
3. Set `OIDC_ISSUER_URL` to the `issuer` the provider's discovery
   document names (such as `https://auth.example.com`), `OIDC_CLIENT_ID`
   and `OIDC_CLIENT_SECRET`, on the stack's Settings page or with
   `homelab stacks var set homarr <NAME> [--secret] --value-stdin`.
4. Restart `podman-homarr.service` on the stack's page, or with
   `homelab services restart homarr-podman-homarr`. The login page then
   has a button for the provider. Homarr turns it on only when all three
   are set.

Every account the provider lets through gets a Homarr user at its first
sign-in, in the group `everyone`. Limit who may use the client in your
provider. To make someone an administrator, add a Homarr group with the
admin permission under Users, Groups, named like a group your provider
sends in the `groups` claim.

A provider served by the same host, or on the internet, needs no grant.
One elsewhere on your network needs an egress grant:
`homelab stacks egress add homarr <address> 443/tcp`.

## An integration with another stack

An integration lets Homarr's server call an app's API, for widgets such
as a calendar or a download queue. It needs a way in from the Homarr
stack. As an example, Sonarr in a stack installed as `downloaders`:

1. Link the two: `homelab stacks link add homarr downloaders`, or Other
   stacks on the stack's Access page. The linked stack then answers at
   its installed name, on the ports its firewall opens.
2. Restart `podman-homarr.service`. Homarr's container reads the names
   of linked stacks when it starts.
3. Under Manage, Integrations, New integration, pick Sonarr. Enter
   `http://downloaders:8989` as the URL and Sonarr's API key. Put
   Sonarr's own address, such as `https://sonarr.<your domain>`, under
   External URL, for the links your browser opens.
4. Test connection and create. Then add a widget that uses it, such as
   Calendar, to a board.

Homarr encrypts the API key in its database with
`SECRET_ENCRYPTION_KEY`. A device on your network, rather than a stack,
needs an egress grant: `homelab stacks egress add homarr <address>
<port>/tcp`.

## Docker and Kubernetes

Homarr can list and control containers through a Docker or Podman socket,
and Kubernetes. Neither is there for it on homelab-ngx: stacks are not
Docker containers, and the stack gives Homarr no socket. The stack sets
`ENABLE_DOCKER=false`, so those pages stay off.

## The encryption key

`SECRET_ENCRYPTION_KEY` encrypts the passwords and API keys of the
integrations. Leave the variable unset and the stack makes a key at its
first start (`openssl rand -hex 32`) and keeps it in
`/var/lib/homarr-secrets`, which only root reads. To use your own, set the
variable to 64 hex characters before the first start. Changing it later
leaves the stored secrets unreadable.

## Backup and restore

The database is backed up as a copy, `db.sqlite` in
`/var/backup/homarr`, made with SQLite's backup command while Homarr
runs. It holds the boards, apps, integrations, users and settings. The
live database is left out, since a file copy of it can catch a write
halfway. The other two folders add:

- `/var/lib/homarr`: certificates added under Settings. Redis's dump is
  left out; it holds caches and queues that Homarr fills again.
- `/var/lib/homarr-secrets`: the encryption key. Without it the
  integrations' secrets can't be read, so keep it with the database copy.

To restore:

1. Stop `podman-homarr.service` on the stack's page, or
   `homelab services stop homarr-podman-homarr`.
2. Restore the three folders from your backup. Then copy
   `/var/backup/homarr/db.sqlite` to `/var/lib/homarr/db/db.sqlite`, and
   delete any `db.sqlite-wal`, `db.sqlite-shm` or `db.sqlite-journal`
   beside it.
3. Start the service.

To move in from another Homarr, download a backup from its Manage,
Tools, Backup page, then use Restore backup on this one's first setup
page. The file holds the database and the old encryption key, and Homarr
encrypts the secrets again with this stack's key. Keep the file as safe
as the key: it opens every API key in it.

<!-- manifest:start -->
<!-- Made from homelab-stack.json. Change the manifest, not these lines. -->

Homarr dashboard with boards, app links and service integrations.

## Services

- [Homarr](https://homarr.dev) (`podman-homarr.service`): Self-hosted dashboard with service integrations, built-in icons and drag-and-drop editing.

## Grants

You approve each of these before the stack starts.

- Route: `homarr.<your domain>` to port 7575 in the stack.
- Containers: Podman runs in the stack.

## Variables

| Name | Kind | Required | Default | Description |
| --- | --- | --- | --- | --- |
| `OIDC_ISSUER_URL` | env | no |  | Your OIDC provider's issuer URL, such as https://auth.example.com. Set it with the two below to sign in through the provider. |
| `OIDC_CLIENT_ID` | env | no |  | The client ID the provider gave Homarr. |
| `OIDC_CLIENT_SECRET` | secret | no |  | The client secret the provider gave Homarr. |
| `SECRET_ENCRYPTION_KEY` | secret | no |  | The key that encrypts the passwords and API keys Homarr stores, 64 hex characters. Unset, the stack makes one at its first start and keeps it. Those secrets can't be read without it. |

## Backup

The stack recommends these folders. None is backed up until you add it to a backup.

- Database copy: `/var/backup/homarr` in the stack.
- Homarr data: `/var/lib/homarr` in the stack.
  - Without `/db/db.sqlite*`. The live database. The database copy covers it.
  - Without `/redis/**`. Redis's caches and queues. Homarr fills them again.
- Encryption key: `/var/lib/homarr-secrets` in the stack.

A backup run starts `homarr-dump.service` in the stack and waits for it before it copies.

## Health

An update is kept when all of this holds, and rolled back when it does not.

- `podman-homarr.service` is active.
- Port 7575 answers at `/api/health/live`.

Manifest version 1.1, built with nixpkgs `nixos-unstable`. Runs on [homelab-ngx](https://github.com/homelab-ngx/homelab-ngx).

<!-- manifest:end -->

## License

MIT, see [LICENSE](LICENSE). Homarr itself is Apache 2.0.
