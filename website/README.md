# Valey landing page

A static Next.js site (App Router) with Framer Motion and a three.js hero. It is exported to plain HTML, so it can be hosted anywhere.

## Run it

```powershell
cd website
npm install
npm run dev -- -p 3100
```

Open http://localhost:3100.

## Build it

```powershell
npm run build
```

The static site lands in `website/out/`. On Vercel, set the root directory to `website`, keep the Next.js preset and leave the output directory at its default. On Cloudflare Pages, also set the build command to `npm run build` and the output directory to `out`.

## What to edit

- `lib/site.ts`: the download, checksum and contact links, version and developer name.
- `app/page.tsx` and `components/Extras.tsx`: the page copy. Claim rules are in `docs/PLAN.md`, section 11d.
- `components/Phone.tsx`: the phone mockups. They are drawn in HTML for now; replace them with real screenshots once you have them.
- `components/Scene.tsx`: the 3D card fan in the hero.
- `app/globals.css`: all styling and the colour tokens (taken from the app's theme).

The page deliberately makes no "open source" or "secure" claims: the app is a beta with no independent review. Keep it that way until that changes.

The to-do list for launch is in `docs/PLAN.md`, section 11c.
