# Cloudflare Workers (`@opennextjs/cloudflare`) — Next.js Monorepo Auto-Deploy Guide (`dev` & `prod`)

This guide explains how to deploy Next.js apps from a **pnpm + Turborepo monorepo** (including **GitHub Organization** repositories) to **Cloudflare Workers** using `@opennextjs/cloudflare`, with automatic Git-based deployments for separate **`dev`** and **`prod`** environments.

---

## Why This Setup?

- **Zero VPS RAM usage:** Frontend apps (`super-admin`, `creator-dashboard`, `storefront`) run on Cloudflare's edge network instead of consuming RAM on a 2 GB VPS (leaving VPS resources free for the API, Redis, and Nginx Proxy Manager).
- **GitHub Organization friendly:** Cloudflare Workers Builds supports GitHub Organization repositories on the Free plan.
- **Amplify/Vercel-like workflow:** Pushing to `dev` automatically deploys the `dev` Worker (`*-dev.<domain>`), and pushing to `main` automatically deploys the `prod` Worker (`<domain>`).
- **Separate environments:** Each environment has its own Worker, custom domain, build variables, runtime secrets, and deployment history.

### Plan Limits to Keep in Mind
- **Free Plan:** Up to **100 Workers** per account, **3 MB** compressed (gzip) Worker bundle size limit per Worker.
- **Paid Plan ($5/month):** **10 MB** compressed Worker bundle size limit per Worker (needed if larger apps exceed 3 MB gzipped).

---

## Step 1: Configure Each Next.js App in the Monorepo

Repeat these steps for each Next.js app you want to deploy (e.g., `@lms/super-admin`, `@lms/creator-dashboard`, `@lms/storefront`).

### 1.1 Install Dependencies
Run from the monorepo root:

```bash
pnpm --filter @lms/super-admin add @opennextjs/cloudflare
pnpm --filter @lms/super-admin add -D wrangler
```

### 1.2 Create `open-next.config.ts`
Create `apps/<app-name>/open-next.config.ts`:

```ts
import { defineCloudflareConfig } from "@opennextjs/cloudflare";

export default defineCloudflareConfig();
```

### 1.3 Create `wrangler.jsonc`
Create `apps/<app-name>/wrangler.jsonc`:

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

### 1.4 Update `next.config.js`
Cloudflare Workers does not run Next.js's built-in Node.js image optimization server by default. Add `unoptimized: true` inside `images`:

```js
images: {
  unoptimized: true,
  remotePatterns: [
    // existing patterns...
  ],
},
```

### 1.5 Ignore Build Artifacts in Root `.gitignore`
Ensure the root `.gitignore` excludes OpenNext and Wrangler build outputs:

```gitignore
.next/
.open-next/
.wrangler/
out/
```

### 1.6 Test Build & Check Bundle Size Locally
Run the OpenNext build and a Wrangler dry-run to verify the compressed upload size fits within the 3 MB (3072 KiB) Free plan limit:

```bash
pnpm --filter @lms/super-admin exec opennextjs-cloudflare build
pnpm --filter @lms/super-admin exec wrangler deploy --dry-run --outdir .wrangler/dry-run
```

Look for the output line:
```text
Total Upload: xxxx.xx KiB / gzip: xxxx.xx KiB
```
If `gzip` is under `3072 KiB` (3 MB), it fits on the Free plan.

### 1.7 Push Changes to `dev` and `main`
Commit and push the configuration files to both your `dev` and `main` (production) branches on GitHub.

---

## Step 2: Create Separate `dev` and `prod` Workers in Cloudflare Dashboard

With **Process 1 (Dashboard-only, no GitHub Actions required)**, you create **two Workers per app**: one tracking the `dev` branch and one tracking the `main` branch.

### Recommended Naming & Mapping

| App | Package Filter | Dev Worker (`dev` branch) | Prod Worker (`main` branch) |
| :--- | :--- | :--- | :--- |
| Super Admin | `@lms/super-admin` | `lms-super-admin-dev` | `lms-super-admin-prod` |
| Creator Dashboard | `@lms/creator-dashboard` | `lms-creator-dashboard-dev` | `lms-creator-dashboard-prod` |
| Storefront | `@lms/storefront` | `lms-storefront-dev` | `lms-storefront-prod` |

---

### 2.1 Create the `dev` Worker (Example: `lms-super-admin-dev`)

1. Open [Cloudflare Dashboard](https://dash.cloudflare.com/) -> **Workers & Pages** -> **Create** -> **Workers** -> **Import a repository**.
2. Connect **GitHub** and select your organization repository (`Logicford-SaaS/lms-saas-platform`).
3. Fill in the **Set up your application** form:
   - **Project name:** `lms-super-admin-dev`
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
4. Scroll down to configure **Build watch paths** and **Variables**:
   - **Include paths (Build watch paths):**
     - `apps/super-admin/**`
     - `packages/**`
     *(Prevents unnecessary rebuilds when other apps in the monorepo change.)*
   - **Build Variables** (required for `NEXT_PUBLIC_*` variables because Next.js inlines them at build time):
     - `NEXT_PUBLIC_API_URL` = `https://lms-dev-api.logicford.com`
     - `NEXT_PUBLIC_CREATOR_DASHBOARD_URL` = `https://creator-dev.logicford.com`
5. Click **Deploy**.
6. **Important — Switch Production Branch to `dev`:**
   - Once the project is created, open the Worker -> **Settings** -> **Build** -> **Branch control** (or **Production branch**).
   - Change the production branch from `main` to **`dev`** and save.
   - From now on, every `git push` to `dev` will automatically build and deploy `lms-super-admin-dev`.

---

### 2.2 Create the `prod` Worker (Example: `lms-super-admin-prod`)

Repeat **Workers & Pages -> Create -> Workers -> Import a repository** for the same repository:
- **Project name:** `lms-super-admin-prod`
- **Production branch:** `main` (default)
- **Build command:**
  ```bash
  pnpm --filter @lms/super-admin exec opennextjs-cloudflare build
  ```
- **Deploy command:**
  ```bash
  pnpm --filter @lms/super-admin exec wrangler deploy --name lms-super-admin-prod
  ```
- **Preview command:**
  ```bash
  pnpm --filter @lms/super-admin exec wrangler versions upload
  ```
- **Include paths (Build watch paths):** `apps/super-admin/**`, `packages/**`
- **Build Variables:**
  - `NEXT_PUBLIC_API_URL` = `https://lms-prod-api.logicford.com`
  - `NEXT_PUBLIC_CREATOR_DASHBOARD_URL` = `https://creator.logicford.com`

---

## Step 3: Attach Custom Domains & Wildcard Routes

Because your domain (`logicford.com`) is already managed on Cloudflare, DNS records and SSL certificates are provisioned automatically.

### Standard Apps (`super-admin`, `creator-dashboard`)
1. Open the Worker -> **Settings** -> **Domains & Routes** -> **+ Add** -> **Custom domain**.
2. Assign the corresponding domain:
   - `lms-super-admin-dev` -> `admin-dev.logicford.com`
   - `lms-super-admin-prod` -> `admin.logicford.com`
   - `lms-creator-dashboard-dev` -> `creator-dev.logicford.com`
   - `lms-creator-dashboard-prod` -> `creator.logicford.com`

### Multi-Tenant Wildcard Domains (`storefront`)
If `storefront` serves academy subdomains (e.g., `*.logicford.com`):
1. Ensure a **Proxied (Orange Cloud)** wildcard DNS record (`*` -> `A` `192.0.2.1` or `AAAA` `100::`) exists in Cloudflare **DNS -> Records**.
2. Open `lms-storefront-prod` -> **Settings** -> **Domains & Routes** -> **+ Add** -> **Route** (instead of Custom Domain).
3. Set the route pattern to `*.logicford.com/*` (and `logicford.com/*` for the apex domain).

---

## Step 4: Day-to-Day Workflow

- **Deploy to Dev:**
  ```bash
  git checkout dev
  git add .
  git commit -m "feat: update ui"
  git push origin dev
  ```
  -> Automatically builds and updates `*-dev.logicford.com`.

- **Deploy to Production:**
  ```bash
  git checkout main
  git merge dev
  git push origin main
  ```
  -> Automatically builds and updates production domains.

---

## Troubleshooting

1. **`NEXT_PUBLIC_*` changes not showing up:**
   - Ensure variables are added under **Build Variables** (not only Runtime Variables) in Cloudflare Worker **Settings -> Build**, then trigger a new deployment.
2. **Preview command fails in monorepo:**
   - Replace the default `npx wrangler preview` with `pnpm --filter <package-name> exec wrangler versions upload`.
3. **Worker exceeds 3 MB Free Plan limit:**
   - Run `wrangler deploy --dry-run` locally to inspect the gzipped size. If it exceeds `3072 KiB`, either trim heavy server-side dependencies or upgrade to the Cloudflare Workers Paid plan ($5/month for 10 MB limit).
4. **Windows warning during local test build:**
   - `@opennextjs/cloudflare` prints a warning when run on Windows (`OpenNext is not fully compatible with Windows`). Local builds are fine for checking bundle sizes, while Cloudflare's Git build runners execute on Linux in production.
