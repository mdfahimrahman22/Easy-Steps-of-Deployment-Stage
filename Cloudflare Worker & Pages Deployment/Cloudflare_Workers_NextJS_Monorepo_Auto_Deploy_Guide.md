# Cloudflare Workers (OpenNext) — Next.js Monorepo Auto-Deploy Guide (`dev` & `prod`)

This guide documents how to deploy Next.js apps from a **pnpm monorepo** (including GitHub Organization repositories) to **Cloudflare Workers** using `@opennextjs/cloudflare`, with separate automatic deployments on `dev` and `main`/`prod` branches—using **0% RAM** on your backend VPS.

---

## 1. Why This Architecture?

- **Zero VPS RAM overhead:** Frontends run on Cloudflare's edge network; your VPS only needs to run the backend API, database/Redis, and reverse proxy.
- **GitHub Organization friendly:** Cloudflare Workers Builds connects to GitHub Organization repositories on the **Free Plan**.
- **Separate `dev` & `prod` environments:** Each environment gets its own Worker, branch trigger, environment variables, custom domain, logs, and rollback history.
- **Free Plan limits to keep in mind:**
  - Up to **100 Workers** per account.
  - **3 MB compressed** Worker bundle size limit on the Free Plan (**10 MB** on the $5/month Paid Plan).

---

## 2. Step 1 — Configure the Next.js App for Cloudflare

Repeat these steps for each Next.js app in your monorepo (example below uses `apps/super-admin` / `@lms/super-admin`).

### 2.1 Install `@opennextjs/cloudflare` and `wrangler`

Run from the monorepo root:

```bash
pnpm --filter @lms/super-admin add @opennextjs/cloudflare
pnpm --filter @lms/super-admin add -D wrangler
```

### 2.2 Create `open-next.config.ts`

Create `apps/super-admin/open-next.config.ts`:

```ts
import { defineCloudflareConfig } from "@opennextjs/cloudflare";

export default defineCloudflareConfig();
```

### 2.3 Create `wrangler.jsonc`

Create `apps/super-admin/wrangler.jsonc`:

```jsonc
{
  "$schema": "node_modules/wrangler/config-schema.json",
  "name": "lms-super-admin",
  "main": ".open-next/worker.js",
  "compatibility_date": "2025-03-01",
  "compatibility_flags": ["nodejs_compat"],
  "assets": {
    "directory": ".open-next/assets",
    "binding": "ASSETS"
  }
}
```

### 2.4 Update `next.config.js`

Cloudflare Workers does not include Next.js's built-in Node image optimization server by default. Add `unoptimized: true` under `images` in `apps/super-admin/next.config.js`:

```js
images: {
  unoptimized: true,
  remotePatterns: [
    { protocol: 'https', hostname: '**' },
  ],
},
```

### 2.5 Update Root `.gitignore`

Ensure `.open-next/` and `.wrangler/` are ignored in the root `.gitignore`:

```gitignore
# Next.js / Cloudflare Build Outputs
.next/
.open-next/
.wrangler/
out/
```

### 2.6 Test Build & Check Bundle Size Locally

Run from the monorepo root:

```bash
pnpm --filter @lms/super-admin exec opennextjs-cloudflare build
pnpm --filter @lms/super-admin exec wrangler deploy --dry-run --outdir .wrangler/dry-run
```

Verify in the output that `gzip` upload size is under **3072 KiB (3 MB)** for the Free Plan (for example, `Total Upload: 6528.87 KiB / gzip: 1348.33 KiB`).

### 2.7 Commit & Push

Commit the configuration files and push them to both your `dev` and `main` (or `prod`) branches.

---

## 3. Step 2 — Create Separate `dev` & `prod` Workers in Cloudflare Dashboard

With Cloudflare Workers Builds (Process 1), create **2 Workers per app**—one tracking `dev` and one tracking `main` (or `prod`).

### 3.1 Create the `dev` Worker

1. Open [Cloudflare Dashboard](https://dash.cloudflare.com/) -> **Workers & Pages** -> **Create** -> **Workers** -> **Import a repository**.
2. Select **GitHub**, authorize your GitHub Organization, and select your monorepo (`lms-saas-platform`).
3. Fill in **Set up your application**:
   - **Project name:** `lms-super-admin-dev` *(this is your Worker Name)*
   - **Build command:**
     ```bash
     pnpm --filter @lms/super-admin exec opennextjs-cloudflare build
     ```
   - **Deploy command:**
     ```bash
     pnpm --filter @lms/super-admin exec wrangler deploy --name lms-super-admin-dev
     ```
   - **Preview command:**
     ```bash
     pnpm --filter @lms/super-admin exec wrangler versions upload
     ```
4. Scroll down in the setup modal to configure:
   - **Build watch paths (Include):**
     - `apps/super-admin/**`
     - `packages/**`
     *(Prevents rebuilding `super-admin` when unrelated apps change.)*
   - **Build variables & Secrets:** Add your `dev` environment variables (especially all `NEXT_PUBLIC_*` variables, since Next.js inlines them at build time):
     - `NEXT_PUBLIC_API_URL` = `https://lms-dev-api.logicford.com`
     - `NEXT_PUBLIC_CREATOR_DASHBOARD_URL` = `https://creator-dev.logicford.com`
5. Click **Deploy**.
6. **Set Production branch to `dev`:**
   - If the initial modal did not show a branch selector, open your newly created `lms-super-admin-dev` Worker -> **Settings** -> **Build** -> **Branch control** (or **Production branch**).
   - Change the production branch from `main` to `dev` and save.
   - From now on, every `git push` to `dev` automatically builds and deploys `lms-super-admin-dev`.

### 3.2 Create the `prod` Worker

Repeat **Workers & Pages -> Create -> Workers -> Import a repository** for the same repository:
- **Project name:** `lms-super-admin-prod`
- **Production branch:** `main` (or `prod`)
- **Build command:** `pnpm --filter @lms/super-admin exec opennextjs-cloudflare build`
- **Deploy command:** `pnpm --filter @lms/super-admin exec wrangler deploy --name lms-super-admin-prod`
- **Preview command:** `pnpm --filter @lms/super-admin exec wrangler versions upload`
- **Build watch paths (Include):** `apps/super-admin/**`, `packages/**`
- **Build variables:** Production URLs (e.g., `NEXT_PUBLIC_API_URL=https://lms-prod-api.logicford.com`).

---

## 4. Step 3 — Attach Custom Domains & Wildcard Routes

Because your domain DNS is already managed by Cloudflare, SSL and DNS records are provisioned automatically.

### Standard Subdomains (`super-admin`, `creator-dashboard`)
1. Open the Worker -> **Settings** -> **Domains & Routes** -> **+ Add** -> **Custom domain**.
2. Add:
   - `lms-super-admin-dev` -> `admin-dev.logicford.com`
   - `lms-super-admin-prod` -> `admin.logicford.com`

### Multi-Tenant Wildcard Subdomains (`storefront` with `*.logicford.com`)
If an app handles dynamic tenant subdomains (`*.logicford.com`):
1. Ensure a wildcard DNS record (`*` -> proxied `AAAA 100::` or your dummy proxied record) exists in Cloudflare DNS.
2. In the Worker -> **Settings** -> **Domains & Routes** -> **+ Add** -> **Route**.
3. Add `*.logicford.com/*` (or `*.dev.logicford.com/*` for dev) and select your zone.

---

## 5. Monorepo App Matrix Reference

| App Package | Worker Name (`dev` / `prod`) | Watch Paths | Example Domains (`dev` / `prod`) |
| :--- | :--- | :--- | :--- |
| `@lms/super-admin` | `lms-super-admin-dev`<br>`lms-super-admin-prod` | `apps/super-admin/**`<br>`packages/**` | `admin-dev.logicford.com`<br>`admin.logicford.com` |
| `@lms/creator-dashboard` | `lms-creator-dashboard-dev`<br>`lms-creator-dashboard-prod` | `apps/creator-dashboard/**`<br>`packages/**` | `creator-dev.logicford.com`<br>`creator.logicford.com` |
| `@lms/storefront` | `lms-storefront-dev`<br>`lms-storefront-prod` | `apps/storefront/**`<br>`packages/**` | `dev.logicford.com`<br>`logicford.com` + `*.logicford.com/*` |

---

## 6. Troubleshooting

- **`NEXT_PUBLIC_*` variable is `undefined` or using fallback in browser:**
  Ensure the variable is added under **Build variables** (not only Runtime variables) in the Worker's build settings, then trigger a new deployment.
- **Deploy fails due to Worker size > 3 MB:**
  Run `wrangler deploy --dry-run` locally to inspect the gzip size. If a large app exceeds 3 MB compressed, either trim heavy server-side dependencies or upgrade to the **Workers Paid ($5/month)** plan (10 MB limit).
- **Preview command fails in monorepo root:**
  Replace the default `npx wrangler preview` with `pnpm --filter <package-name> exec wrangler versions upload` (or clear it if previews are not needed).
- **Unwanted builds across apps:**
  Double-check **Build watch paths** so each Worker only watches its own `apps/<app>/**` directory and shared `packages/**`.
