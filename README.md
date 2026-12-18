# Briofolk

**Source-available (`FSL-1.1`) Basecamp alternative for freelancer-heavy agencies—with unlimited freelancers & clients, hidden studio margins, and a built-in voice-and-text AI Project Manager Agent.**

[Self-Host Quickstart](#quickstart-self-hosting-with-docker-compose) · [Managed Hosting & Private Setup](https://briofolk.com/pricing) · [Discussions](https://github.com/pavan-gaikwad/briofolk/discussions) · [Commercial License](#source-available-fsl-11--no-pr-policy)

![Briofolk — Source-available project management for agencies](public/og-card.png)

---

## What Makes Briofolk Different

Most project management tools charge per seat or cap external guests, forcing small agencies to scatter briefs, approvals, and freelancer fees across chats and spreadsheets. Briofolk is a calm, self-hostable Rails 8 workspace built around how creative and agency teams actually deliver client work:

- **Core Team vs. Freelancer Door vs. Client Door:** Core staff manage the full project internally while freelancers and clients open dedicated magic-link **Guest Rooms** directly in their browser—no guest accounts, passwords, or per-guest seat fees. Client visibility on Tasks, Message Board posts, and Project Files is opt-in per studio and locked at creation time so internal work never leaks into a client room.
- **Built-in AI Project Manager Agent (`PM_ASSISTANT`):** A voice-and-text assistant built directly into the Rails app with **13 scoped Rails tools** (`search_tools`, `inspect_workspace`, `inspect_project`, `create_or_edit_tasks`, `complete_or_reopen_tasks`, `manage_subtasks`, `manage_phases`, `move_or_reorder_tasks`, `create_project_from_template`, `manage_dependencies`, `draft_board_post`, `record_decision`, `delete_or_archive_work`). It enforces private-project permissions server-side, requires single-use signed confirmation gates before destructive or client-facing actions, and runs bring-your-own-key (BYOK) against any OpenAI-compatible API.
- **Versioned Deliverables → 1-Click Approvals → Durable Decisions:** Track deliverables through `Requested → Submitted → Changes Requested → Approved` with full version history. Client approvals automatically log permanent, searchable **Decisions**—and core staff can also promote key conversation messages into Decisions.
- **Project Budgets, Freelancer Fees & Hidden Studio Margins:** Record overall project budgets, negotiated freelancer fees (including multi-project shared engagements with custom allocations), expected income, partial settlements, and reversal history right beside the work—while keeping internal budgets and studio margins completely hidden from guests. *(Briofolk tracks money beside the work; it does not invoice or move funds.)*
- **Structured Daily Delivery:** Grouped task lists and subtasks, Message Boards, scoped project chat with `@mentions`, reusable nested templates (with a 15-template starter library), explicit cross-project dependencies with downstream impact notes, private projects, a Clients & People directory, private file storage with per-download access checks, and **Studio Now** to surface reviews, blockers, upcoming sessions, and due money in one place.

---

## Quickstart: Self-Hosting with Docker Compose

Briofolk ships with a vendor-neutral Docker Compose stack (`compose.selfhost.yaml`) that builds directly from the included `Dockerfile`—no private container registry required.

### Prerequisites

- Docker Engine and the Docker Compose v2 plugin (`docker compose`)
- Any Linux VPS or local machine (tested on Ubuntu 24.04 VPS providers such as Hetzner, DigitalOcean, and AWS EC2; 2 vCPU / 4 GB RAM recommended if building the image on the server)
- A domain name pointing (`A` record) to your server for automatic HTTPS via Caddy

### 1. Clone and configure

```sh
git clone https://github.com/pavan-gaikwad/briofolk.git
cd briofolk
cp .env.selfhost.example .env
chmod 600 .env
```

Generate independent secrets and paste them into `.env`:

```sh
openssl rand -hex 64   # -> SECRET_KEY_BASE
openssl rand -hex 32   # -> POSTGRES_PASSWORD
```

Edit `.env` and set:

- `APP_HOST` — your public domain without `https://` or a path (for example `projects.youragency.com`)
- `SECRET_KEY_BASE` and `POSTGRES_PASSWORD` — the generated secrets above (keep these stable across updates)
- `RESEND_API_KEY` and `MAIL_FROM` *(optional for initial boot; required to send core/guest invitations, password resets, and notification emails via Resend's HTTPS API over port 443)*

### 2. Build and start the stack

```sh
docker compose -f compose.selfhost.yaml up -d --build
```

This starts four services:

1. **`db`** — PostgreSQL 18 (`postgres:18-alpine`) with a persistent `postgres_data` volume
2. **`app`** — Rails 8 production app via Thruster, persistent `uploads` volume at `/rails/storage`, automatic `db:prepare` on startup, and `/up` healthcheck
3. **`notifications`** — Background email notification worker (`./bin/rails notifications:work`)
4. **`proxy`** — Caddy 2 (`caddy:2-alpine`) with automatic HTTPS and `flush_interval -1` on `/studios/*/assistant/runs` for SSE streaming

Check container health and logs:

```sh
docker compose -f compose.selfhost.yaml ps
docker compose -f compose.selfhost.yaml logs -f app
```

Once healthy, open `https://<APP_HOST>/registration/new` to create your first studio.

### Already running Coolify, Nginx, Traefik, or Cloudflare Tunnel?

Set `COMPOSE_PROFILES=` (empty) in `.env` so the bundled Caddy proxy does not claim ports 80/443, and add a small override file (`compose.selfhost.override.yaml`):

```yaml
services:
  app:
    ports:
      - "127.0.0.1:3000:80"
```

Start with:

```sh
docker compose -f compose.selfhost.yaml -f compose.selfhost.override.yaml up -d --build
```

Point your existing reverse proxy or tunnel to `http://127.0.0.1:3000`, ensure it terminates HTTPS and forwards `X-Forwarded-Proto: https`, and **disable response buffering on `/studios/*/assistant/runs`** so AI PM Agent streaming works smoothly.

---

## Enabling the Built-in AI Project Manager Agent (BYOK)

Briofolk runs cleanly without any AI credentials. To turn on the voice-and-text AI PM Agent on your self-hosted instance:

1. Add your OpenAI-compatible API key in `.env`:
   ```sh
   OPENAI_API_KEY=sk-...
   # Optional overrides:
   OPENAI_BASE_URL=https://api.openai.com/v1
   PM_AGENT_MODEL=gpt-4.1-mini
   PM_AGENT_TRANSCRIBE_MODEL=gpt-4o-mini-transcribe
   PM_AGENT_MONTHLY_TURN_LIMIT=300
   ```
   *(You may also use `PM_AGENT_API_KEY` instead of `OPENAI_API_KEY`.)*
2. Recreate the app containers so they pick up the updated environment:
   ```sh
   docker compose -f compose.selfhost.yaml up -d
   ```
3. In Briofolk, open **Studio settings**, check **Enable Briofolk PM Assistant**, and save.

---

## Backup & Restore

Named Docker volumes (`postgres_data` and `uploads`) survive container rebuilds, but they are not off-server backups. Always back up both volumes together along with `.env`.

### Create a paired backup

```sh
mkdir -p backups && chmod 700 backups
umask 077
docker compose -f compose.selfhost.yaml stop app notifications
docker compose -f compose.selfhost.yaml exec -T db pg_dump -U briofolk -d briofolk -Fc > backups/briofolk.dump
docker compose -f compose.selfhost.yaml run --rm --no-deps --entrypoint tar app -C /rails/storage -czf - . > backups/uploads.tar.gz
docker compose -f compose.selfhost.yaml start app notifications
```

Copy `backups/briofolk.dump`, `backups/uploads.tar.gz`, and `.env` to secure off-server storage.

### Restore into a fresh stack

```sh
docker compose -f compose.selfhost.yaml up -d --wait db
docker compose -f compose.selfhost.yaml exec -T db pg_restore --exit-on-error --no-owner -U briofolk -d briofolk < backups/briofolk.dump
docker compose -f compose.selfhost.yaml run --rm --no-deps -T --entrypoint tar app -C /rails/storage -xzf - < backups/uploads.tar.gz
docker compose -f compose.selfhost.yaml up -d --wait
```

Never run `docker compose down -v` on a live instance—it deletes your database and upload volumes.

---

## Local Development

Requires Ruby `4.0.10`, Bundler, and Docker (for the local PostgreSQL 18 container on `127.0.0.1:55432`).

```sh
bin/setup --skip-server
bin/dev
```

- Open `http://localhost:3000/registration/new` to create a studio, or `http://localhost:3000/session/new` to sign in.
- Development emails are written to ignored files in `tmp/mail` instead of being sent externally.
- Optional populated demo workspace (development only):
  ```sh
  bin/rails runner db/seeds/development_demo.rb
  ```
  Sign in as `demo@example.com` / `BriofolkDemo2026!` to explore **Demo Studio**.

### Running checks

```sh
bin/rails test
bin/rails test:system
bin/rubocop
bin/brakeman --quiet --no-pager
```

---

## Support Boundary

- **Self-hosted community support:** Ask self-hosting questions and share ideas in [GitHub Discussions](https://github.com/pavan-gaikwad/briofolk/discussions), and report reproducible bugs via [GitHub Issues](https://github.com/pavan-gaikwad/briofolk/issues/new/choose). We do not provide free private server debugging.
- **Managed hosting, setup, migrations & custom work:** Want managed cloud hosting (zero DevOps, daily backups, configured email deliverability, and AI PM included), done-for-you private server setup, migrations, or custom features? Visit **[briofolk.com/pricing](https://briofolk.com/pricing)** or email **[hello@briofolk.com](mailto:hello@briofolk.com?subject=Briofolk%20Hosted%20%2F%20Setup%20Inquiry)**.

---

## Source-Available (`FSL-1.1`) & No-PR Policy

Briofolk is **Source-Available** software licensed under the **Functional Source License, Version 1.1, Apache 2.0 Future License (`FSL-1.1-Apache-2.0`)**. See [LICENSE](LICENSE) for the full terms.

- **Free** to inspect, modify, and self-host internally for your own studio or agency.
- **Not permitted** to offer Briofolk as a hosted or managed competing product or service (commercial and white-label licenses are available via **[hello@briofolk.com](mailto:hello@briofolk.com?subject=Briofolk%20Commercial%20License%20Inquiry)**).

Each release converts automatically to the Apache 2.0 license two years after publication.

**No External Pull Requests:** Briofolk is source-available, not open-contribution. We keep development internal to move fast and maintain clean copyright ownership, so we do not review or merge external pull requests (see [CONTRIBUTING.md](CONTRIBUTING.md)). For security reports, see [SECURITY.md](SECURITY.md).
