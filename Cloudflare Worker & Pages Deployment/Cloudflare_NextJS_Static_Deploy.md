# Deploy Next.js (Static Export) on Cloudflare Workers & Pages

This guide covers deploying a client-side Next.js app (no SSR/API routes) to Cloudflare using static export (`output: "export"`).

## 1. Configure `next.config.ts`

Enable static export and unoptimized images:

```ts
import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  reactStrictMode: false,
  output: "export",
  images: {
    unoptimized: true,
  },
};

export default nextConfig;
```

Verify locally that `npm run build` generates the `out/` directory.

## 2. Add `wrangler.jsonc` (for Cloudflare Workers Static Assets)

If deploying via Cloudflare's **Workers** ("Create an app" → Git integration with `npx wrangler deploy`), add `wrangler.jsonc` in the project root:

```jsonc
{
  "name": "<your-app-name>",
  "compatibility_date": "2026-12-02",
  "assets": {
    "directory": "./out"
  },
  "observability": {
    "enabled": true,
    "traces": {
      "enabled": true
    }
  }
}
```

## 3. Cloudflare Dashboard Build Settings

### Option A: Workers (Git Integration — Default "Create an app" flow)
- **Build command:** `npm run build`
- **Deploy command:** `npx wrangler deploy`
- **Preview command:** `npx wrangler preview`
- **Environment variables (Advanced settings):**
  - `NODE_VERSION` = `22` (Next.js 16+ requires Node 20+)
  - `NEXT_PUBLIC_*` variables (e.g. `NEXT_PUBLIC_API_BASE_URL`)

### Option B: Classic Cloudflare Pages
- On **Workers & Pages → Create**, click **"Looking to deploy Pages?" → Get started**.
- **Build command:** `npm run build`
- **Build output directory:** `out`
- **Environment variables:** `NODE_VERSION` = `22` and any `NEXT_PUBLIC_*` variables.

## 4. Post-Deploy Notes
- **CORS:** Ensure the backend API allows requests from your `*.workers.dev` / `*.pages.dev` and custom domains.
- **Env Var Updates:** `NEXT_PUBLIC_*` values are baked in at build time; trigger a new deployment after changing them.
- **SSR / API Routes:** If you later add server-side features (`getServerSideProps`, API routes, Server Actions), follow [Cloudflare_NextJS_vinext_SSR_Deploy.md](./Cloudflare_NextJS_vinext_SSR_Deploy.md) using [vinext](https://github.com/cloudflare/vinext) on Cloudflare Workers instead of static export.
