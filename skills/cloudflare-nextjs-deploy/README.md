# `cloudflare-nextjs-deploy` Skill — Installation & Usage Guide

This skill teaches **Antigravity** and **Claude Code** how to deploy any Next.js app (static export, full-stack OpenNext, single-branch, multi-branch `dev`/`prod`, or monorepos like `pnpm`/Turborepo) to Cloudflare with GitHub auto-deploy.

---

## 1. Install on Any PC

Copy the `cloudflare-nextjs-deploy` folder into your global skills directory:

### Antigravity

- **Windows (PowerShell):**
  ```powershell
  Copy-Item -Recurse -Force "W:\Github\Easy-Steps-of-Deployment-Stage\skills\cloudflare-nextjs-deploy" "$env:USERPROFILE\.gemini\config\skills\cloudflare-nextjs-deploy"
  ```
- **macOS / Linux:**
  ```bash
  mkdir -p ~/.gemini/config/skills
  cp -r /path/to/Easy-Steps-of-Deployment-Stage/skills/cloudflare-nextjs-deploy ~/.gemini/config/skills/
  ```

### Claude Code

- **Windows (PowerShell):**
  ```powershell
  Copy-Item -Recurse -Force "W:\Github\Easy-Steps-of-Deployment-Stage\skills\cloudflare-nextjs-deploy" "$env:USERPROFILE\.claude\skills\cloudflare-nextjs-deploy"
  ```
- **macOS / Linux:**
  ```bash
  mkdir -p ~/.claude/skills
  cp -r /path/to/Easy-Steps-of-Deployment-Stage/skills/cloudflare-nextjs-deploy ~/.claude/skills/
  ```

*(Restart or open a new conversation after copying so the agent discovers the skill.)*

---

## 2. Prerequisites

1. **Cloudflare CLI auth:** Run `npx wrangler login` once on the machine (or sign in to the **Cloudflare** plugin in Antigravity).
2. **GitHub connection:** Make sure your GitHub organization/repository is accessible to Cloudflare Workers Builds (via GitHub App authorization in Cloudflare Dashboard).

---

## 3. How to Use

Open a new chat in Antigravity or Claude Code and ask naturally:

- **Single project:**
  > Deploy `W:\Github\NextJS\my-app` to Cloudflare Pages/Workers.
- **Multi-branch (`dev` and `prod`):**
  > Deploy `W:\Github\NextJS\smart-sohay-admin-nextjs` to Cloudflare for both `dev` and `main` branches with GitHub auto-deploy.
- **Monorepo:**
  > Deploy `apps/admin` and `apps/web` from `W:\Github\NodeJS\sohay-ielts` to Cloudflare.

### What the AI Will Confirm With You

Before changing files or deploying, the AI will ask you to confirm:
1. **Cloudflare Account:** Which Cloudflare account email / ID to deploy to (if you have multiple accounts).
2. **Branches & Apps:** Whether you want single-branch or separate `dev`/`prod` apps (and for monorepos, which `apps/*` to deploy).
3. **Environment Variables:** Separate `dev` and `prod` values for `NEXT_PUBLIC_*` variables (it will not assume `localhost` or `.env.local` values apply to production).

### Files in This Folder

- `SKILL.md` — The agent instruction file read automatically by Antigravity / Claude Code.
- `README.md` — This installation and usage guide.
