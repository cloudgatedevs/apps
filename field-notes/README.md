# Field Notes

Install from the Cloudgate App Store for three illustrated activities. Readers can try a ten-minute walk, a listening exercise or a colour sketch, save favourites and switch between light and dark themes. The app runs as an installable React web app on desktop and mobile.

## Roll out

1. Choose **Field Notes** in the App Store and deploy to sandbox first. The app uses Cloudgate IdP for accounts. Allow the published origin for sign-in and test the return to the app.
2. Check **Profile** with a test reader. The inbox at `/#account` shows their Cloudgate notifications and lets them mark messages as read. Authorized owners can access the SDK tools at `/backoffice` via the Cloudgate footer link.
3. For optional Web Push, configure the exact sandbox hostname for the tenant and environment on the Cloudgate server. Keep the VAPID private key on the server. Test delivery on a supported device before enabling alerts for the production hostname.
4. After verifying the sandbox, deploy to production. Each environment receives its own web app ID and environment from the App Store. Production and sandbox share source.

The installation bundle explicitly lists zero workflow projects. Field Notes uses the built-in IdP services and needs no custom controller, database, workflow signing credentials or wallet. The App Store renders `.env.example` with the public SDK values. The workflow project path is empty.

## Installation and alerts

Use **Profile → Add to home screen** or your browser’s install option. On iPhone and iPad, launch the installed Home Screen app before enabling alerts. The service worker requires HTTPS or localhost, and registers in a built app. Serve `dist/` from the origin root with `index.html` fallback for app routes. Serve the manifest, icons, `/offline.html` and `/sw.js` directly.

Sign in, select **Turn on alerts** and allow notifications. To check real delivery, send a test inbox notification to the signed-in sandbox account with the app closed. The alert displays generic text. Opening it loads the authenticated inbox. **Turn off alerts** or **Sign out** unsubscribes the browser. Check that another test message appears in the inbox alone.

Reading reminders use an independent in-app timer and work while the tab stays open. Closing or reloading the tab clears the timer. Bookmarks and theme preferences stay in the browser profile, including across sign-outs. If browser storage is unavailable they last for the current visit. The offline fallback lets readers retry when connected. It does not store inbox messages or account pages.

## Run locally

Use Node.js 24. Run `npm ci` and `npm run dev` in this folder. Reading and bookmarking work without a Cloudgate connection. The default development port is 3011.

| Command | Purpose |
| --- | --- |
| `npm run build:dev` | Build sandbox assets using Vite development mode |
| `npm run build` | Build production assets |
| `npm run preview` | Serve the current build locally |
| `npm test` | Check installation files and service worker request handling |
| `npm run test:ui` | Check mobile and desktop reading, bookmarks, reminders, offline fallback, sign-in, owner access and Web Push |
| `npm run banner` | Rebuild the 11:5 App Store banner from the live Explore illustration |

For UI tests or banner generation, install Chromium with `npx playwright install chromium` or set `PLAYWRIGHT_CHANNEL=chrome` for installed Chrome. Browser tests use isolated builds and simulated API responses, permissions and subscriptions. They do not contact a tenant or send notifications.
