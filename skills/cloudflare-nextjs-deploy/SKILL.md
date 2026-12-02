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

## 2. Confirm Account, Branches, and Environment Variables

Before modifying or deploying:
1. **Cloudflare Account:** Run `npx wrangler whoami` (or Cloudflare MCP `execute` `GET /accounts`). If multiple accounts exist, **always** confirm which account email/ID to target and set `CLOUDFLARE_ACCOUNT_ID` explicitly on every Wrangler/OpenNext command.
2. **Branches & Worker Names:** Confirm the `dev` and `prod` branch names (e.g., `dev` → `<app>-dev`, `main` → `<app>-prod`).
3. **Environment Variables:** Check `.env.local` and search the codebase for `NEXT_PUBLIC_*` variables. Remember `next build` bakes `NEXT_PUBLIC_*` into client bundles at **build time** (and shell env vars override `.env.local`).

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
4. **Post-Deploy Verification:**
   - Test both `*.workers.dev` URLs with `curl -I` to confirm routing/middleware works.
   - Remind the user to attach custom domains in **Settings → Domains & Routes** and allow CORS on the backend APIs for the new `*.workers.dev` and custom domains.
