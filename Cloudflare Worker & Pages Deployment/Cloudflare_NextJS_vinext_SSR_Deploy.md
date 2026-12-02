# Deploy Next.js (SSR / Pages Router / App Router) on Cloudflare Workers with `vinext`

Use this guide when a Next.js app uses **SSR** (`getServerSideProps`, API routes, dynamic server routes, or Server Actions) and cannot use `output: "export"`.

> For purely client-side Next.js apps, see [Cloudflare_NextJS_Static_Deploy.md](./Cloudflare_NextJS_Static_Deploy.md).

---

## 1. Check Compatibility & Initialize `vinext`

Run the compatibility check in the project root:

```powershell
npx vinext check
```

Initialize `vinext` for Cloudflare Workers (legacy Wrangler config works directly with Cloudflare Git Builds `npx wrangler deploy`):

```powershell
npx vinext init --platform=cloudflare --name=<app-name> --legacy-wrangler-cloudflare-init
```

This generates `vite.config.ts`, `wrangler.jsonc`, and adds `dev:vinext`, `build:vinext`, `start:vinext`, `deploy:vinext` scripts to `package.json`.

---

## 2. Common Gotchas & Fixes (Verified on Next.js 13 + Cloudflare CI)

1. **React 19 Requirement:**
   - `vinext` imports `renderToReadableStream` from `react-dom/server` and requires `react@^19.3.1` and `react-dom@^19.3.1`.
   - Upgrade if on React 18:
     ```powershell
     npm install react@^19.3.1 react-dom@^19.3.1 --legacy-peer-deps
     ```

2. **Avoid Yarn 1 `yarn.lock` in Cloudflare CI (`YN0028` error):**
   - Cloudflare's build image uses **Yarn 4** (`--immutable`), which fails when migrating a Yarn 1 `yarn.lock`.
   - **Fix:** Remove `yarn.lock`, add `.npmrc` with `legacy-peer-deps=true`, and generate a **cross-platform** `package-lock.json` (so Linux native bindings like `@rolldown/binding-linux-x64-gnu` are included even when generated from Windows):
     ```powershell
     # Run in a clean temp folder containing only package.json and .npmrc (no node_modules)
     npm install --package-lock-only --os=linux --os=win32 --cpu=x64
     ```

3. **CommonJS `require('next/dynamic')` → ESM `import`:**
   - Worker bundles run as ESM. `const { default: dynamic } = require('next/dynamic')` can resolve `dynamic` as `undefined` (`TypeError: ... is not a function` during `wrangler deploy`).
   - **Fix:** Replace with:
     ```js
     import dynamic from 'next/dynamic'
     ```

4. **CommonJS Default Export Double-Wrapping (React Error #130 / White Screen):**
   - Older CommonJS React libraries (e.g. `react-player` v2) can be double-wrapped as `{ default: { default: Component } }` in Vite/Rolldown ESM bundles.
   - **Fix:** Unwrap safely:
     ```js
     import ReactPlayerModule from 'react-player'
     const ReactPlayer =
       typeof ReactPlayerModule === 'function'
         ? ReactPlayerModule
         : ReactPlayerModule?.default?.default ||
           ReactPlayerModule?.default ||
           ReactPlayerModule
     ```

5. **`compatibility_date` in `wrangler.jsonc`:**
   - Ensure `compatibility_date` is supported by both Cloudflare and your local `workerd` binary if testing locally with `wrangler dev`.

---

## 3. Cloudflare Dashboard Build Settings

- **Build command:** `npm run build:vinext`
- **Deploy command:** `npx wrangler deploy`
- **Preview command:** `npx wrangler preview`
- **Environment variables (Advanced settings):**
  - `NODE_VERSION` = `22`
  - Any `NEXT_PUBLIC_*` variables (e.g., `NEXT_PUBLIC_API_BASE_URL`)

---

## 4. Verify Locally Before Pushing

```powershell
npm run build:vinext
npx wrangler dev --config dist/<app_name_with_underscores>/wrangler.json --port 8787
```

Open `http://127.0.0.1:8787/` and check the browser console for any hydration or runtime errors before pushing.
