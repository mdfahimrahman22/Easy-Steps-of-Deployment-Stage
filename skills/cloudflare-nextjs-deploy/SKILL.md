---
name: cloudflare-nextjs-deploy
description: End-to-end workflow to deploy a Next.js app (single or dev/prod branches) to Cloudflare Workers/Pages with GitHub auto-deploy. Automatically detects whether static export or OpenNext (@opennextjs/cloudflare) is required, configures wrangler.jsonc environments, deploys, and connects GitHub Workers Builds triggers.
---

# Deploy Next.js to Cloudflare (Static or OpenNext + GitHub Auto-Deploy)

Use this skill whenever the user asks to deploy a Next.js project to Cloudflare Pages or Cloudflare Workers (including multi-branch `dev` and `prod` setups with GitHub integration).

## 1. Inspect the Project & Choose Deployment Mode

Inspect `package.json`, `next.config.*`, `middleware.js` / `proxy.ts`, `app/api/`, and `actions/` (`'use server'`):

- **Static Export (`output: "export"`)** — ONLY if the app has **no** `middleware.js`, **no** `app/api/*` route handlers, **no** `'use server'` Server Actions, **no** `cookies()`/`headers()`, and **no** `async headers()` in `next.config.*`. Follow `Cloudflare_NextJS_Static_Deploy.md` in `Easy-Steps-of-Deployment-Stage`.
- **OpenNext (`@opennextjs/cloudflare`) on Cloudflare Workers** — Required if the app uses any of the server features above. Do **not** use legacy `@cloudflare/next-on-pages` for Next.js 15/16 apps.

If the user asked for "Cloudflare Pages" but the app requires OpenNext, explain briefly that `@opennextjs/cloudflare` deploys to Cloudflare Workers (which supports GitHub auto-deploy, custom domains, and previews identically in the **Workers & Pages** dashboard).

## 2. Confirm Account, Branches, and Environment Variables (Ask User Before Building)

Before modifying files or deploying, **always ask the user to confirm** these three items (use `ask_question` where appropriate):

1. **Cloudflare Account:** Run `npx wrangler whoami` (or Cloudflare MCP `execute` `GET /accounts`). List the available accounts and ask the user **which Cloudflare account email / ID** to deploy to. Always set `CLOUDFLARE_ACCOUNT_ID` explicitly on every Wrangler/OpenNext command.
2. **Single vs. Multi-Branch & Monorepo Apps:**
   - If the repo is a **monorepo** (has `pnpm-workspace.yaml`, `turbo.json`, `apps/`, or root `workspaces`), list the deployable frontend apps (e.g., `apps/admin`, `apps/web`) and ask the user **which app(s)** to deploy (each app becomes its own Worker).
   - Ask whether each app needs **single-branch** or **multi-branch** deployment (separate Cloudflare apps for `dev` and `prod`, e.g., `dev` → `<app>-dev`, `main` → `<app>-prod`), and confirm which Git branch maps to each.
3. **Environment Variables (Separate for `dev` and `prod`):**
   - Inspect `.env*` files and search the codebase for all `NEXT_PUBLIC_*` (and any server-side) variables.
   - **Never silently use `localhost` / `127.0.0.1` or assume `.env.local` values apply to production.** If `.env.local` has `localhost` or only one environment's URL, explicitly ask the user to confirm the separate URLs and values for **each** environment (`dev` vs `prod`, e.g., `NEXT_PUBLIC_API_URL`, `NEXT_PUBLIC_APP_ENV`, and API/license keys).
   - Remember `next build` bakes `NEXT_PUBLIC_*` into client bundles at **build time**, and shell env vars override `.env.local`.

## 3. Configure OpenNext & Wrangler

1. **Install dependencies:**
   ```bash
   npm install --save-dev @opennextjs/cloudflare wrangler
   ```
   - If `ERESOLVE` occurs on `next` peer dependency (e.g., `@opennextjs/cloudflare@1.20.x` requires `next@>=15.5.29 <16 || >=16.4.5`), upgrade `next` and `eslint-config-next` to the matching `16.4.x`+ release first, then delete any stale `.next/` directory before building.
   - Remove any `export const runtime = "edge"` if present.

2. **Create `open-next.config.ts`:**
   ```ts
   import { defineCloudflareConfig } from "@opennextjs/cloudflare";

   export default defineCloudflareConfig();
   ```
   *(Omit `r2IncrementalCache` unless R2 is enabled on the target Cloudflare account.)*

3. **Create `wrangler.jsonc`:**
   - Use today's date for `compatibility_date`.
   - Include `"compatibility_flags": ["nodejs_compat", "global_fetch_strictly_public"]`.
   - Include `assets` (`directory: ".open-next/assets"`, `binding: "ASSETS"`), `observability` (`enabled: true`, `traces: { enabled: true }`).
   - For multi-branch (`dev` and `prod`), define `env.dev` and `env.prod`. **Important:** `services`, `images`, and `vars` are **not** inherited by `env.*` in Wrangler—declare `WORKER_SELF_REFERENCE`, `IMAGES`, and `vars` inside **both** `env.dev` and `env.prod`. Keep secret keys (like `NEXT_PUBLIC_FROALA_KEY`) out of `wrangler.jsonc`.

4. **Update `package.json` & `.gitignore`:**
   - Add scripts:
     - `"preview:dev": "opennextjs-cloudflare build --env dev && opennextjs-cloudflare preview --env dev"`
     - `"preview:prod": "opennextjs-cloudflare build --env prod && opennextjs-cloudflare preview --env prod"`
     - `"deploy:dev": "opennextjs-cloudflare build --env dev && opennextjs-cloudflare deploy --env dev"`
     - `"deploy:prod": "opennextjs-cloudflare build --env prod && opennextjs-cloudflare deploy --env prod"`
     - `"cf-typegen": "wrangler types --env-interface CloudflareEnv ./cloudflare-env.d.ts"`
   - Add `/.open-next/` and `.wrangler/` to `.gitignore`.

5. **Verify locally before deploying:**
   - Delete stale `.next` if Next.js was upgraded.
   - Run `npm run cf-typegen`, `npx opennextjs-cloudflare build`, `npm test` (if tests exist), and `npx wrangler deploy --dry-run --env dev` & `--env prod` (confirm 0 warnings and gzip size within Workers limits).

## 4. Commit, Push, Deploy & Connect GitHub (Workers Builds)

1. **Git:** Commit the deployment config and push to the working branch, `dev`, and `main` (only as requested by the user).
2. **Initial Deploy (creates the Workers in Cloudflare):**
   - For **dev** (`CLOUDFLARE_ACCOUNT_ID=<id>`, `NEXT_PUBLIC_API_URL=<dev-url>`, `NEXT_PUBLIC_APP_ENV=development`):
     `npm run deploy:dev`
   - For **prod** (`CLOUDFLARE_ACCOUNT_ID=<id>`, `NEXT_PUBLIC_API_URL=<prod-url>`, `NEXT_PUBLIC_APP_ENV=production`):
     `npm run deploy:prod`
3. **Connect GitHub Auto-Deploy via Cloudflare Builds API (MCP `cloudflare_cloudflare`):**
   - Fetch each Worker's `tag` (`external_script_id`) via `GET /accounts/{account_id}/workers/scripts`.
   - Find an existing `build_token_uuid` via `GET /accounts/{account_id}/builds/tokens` (or create one if none exists).
   - Connect the repo via `PUT /accounts/{account_id}/builds/repos/connections` (`provider_type: "github"`, `provider_account_id`, `provider_account_name`, `repo_id`, `repo_name`).
   - Create triggers via `POST /accounts/{account_id}/builds/triggers` for `dev` (`branch_includes: ["dev"]`, `build_command: "npx opennextjs-cloudflare build --env dev"`, `deploy_command: "npx opennextjs-cloudflare deploy --env dev"`) and `prod` (`branch_includes: ["main"]`, `--env prod`).
   - Set build-time env vars (including `NODE_VERSION: "22"`, `NEXT_PUBLIC_API_URL`, `NEXT_PUBLIC_APP_ENV`, and secrets with `is_secret: true`) via `PATCH /accounts/{account_id}/builds/triggers/{trigger_uuid}/environment_variables`.
   - Verify with `GET /accounts/{account_id}/builds/workers/{script_tag}` that `auto_build_enabled: true` and `git_repository` are set for both Workers.
4. **Monorepo Build Trigger Settings (`pnpm` / `npm` / `yarn` workspaces, `turbo.json`):**
   - Place `open-next.config.ts` and `wrangler.jsonc` inside each app directory (`apps/<app>/`), and run `opennextjs-cloudflare` / `wrangler` commands from that app directory.
   - Keep `root_directory: "/"` in the Cloudflare Build trigger when lockfiles (`pnpm-lock.yaml`) or shared `packages/*` live at the repo root, and run the build/deploy scoped to the app (e.g., `cd apps/<app> && npx opennextjs-cloudflare build --env prod`, `cd apps/<app> && npx opennextjs-cloudflare deploy --env prod` — or `pnpm --filter <app>... build` before `opennextjs-cloudflare` if shared `packages/*` need building first).
   - Set `path_includes` on each trigger to `["apps/<app>/**", "packages/**", "pnpm-lock.yaml", "package.json"]` so unrelated backend/other-app commits don't trigger unnecessary builds.
5. **Post-Deploy Verification:**
   - Test both `*.workers.dev` URLs with `curl -I` to confirm routing/middleware works.
   - Remind the user to attach custom domains in **Settings → Domains & Routes** and allow CORS on the backend APIs for the new `*.workers.dev` and custom domains.
