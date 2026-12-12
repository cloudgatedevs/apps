# Cloudgate Shop

Shop uses `@cloudgatedevs/cloudgate-client-react` 0.3 for the shared back office and Cloudgate connection. One React application serves the public shop and `/admin`. Shop workflows run on managed SQL Server. Upgrading from the SQLite release requires a fresh installation. See [runtime, email and development setup](../SQL-SERVER-REWRITE.md).

## Responsibilities

The SDK supplies sign-in, session refresh, profiles, users and roles, appearance and themes, media, analytics, workflow logs, email settings, payments administration, notifications and developer tools. Those pages and their copied clients have been removed from Shop.

Shop retains its storefront, catalogue and product variants, cart, hosted Wallet checkout and payment returns, customer order history, commerce dashboard, products, categories, stock, orders and refunds, customers, Markdown content pages and contact messages. Business settings live at `/admin/business`. `/admin/settings` controls the public website through the SDK.

## Development and builds

Use the Node.js version listed in the [local requirements](../README.md#local-requirements).

```sh
npm ci
npm run dev         # http://127.0.0.1:3000 and /admin
npm run dev:sdk     # same app, using the local client-react SDK source
npm run build:dev   # development build with source maps for sandbox rollouts
npm run build       # minified production build
```

`npm run dev:sdk` uses `../../client-react` by default, resolved from the Shop directory.
Run `npm install` in that SDK checkout once, then SDK JS, JSX and CSS edits update through Vite
without rebuilding, packing or reinstalling the SDK. Shop's theme and development env files still apply.
Stop any existing Shop dev server before starting this command; both use port 3000.
Ordinary `npm run dev` and builds continue to use the installed SDK package.

For a checkout elsewhere, use `npm run dev:sdk -- --sdk "path/to/client-react"` or set
`CLOUDGATE_SDK_PATH`. `--port` and `--host` override the server address. Restart the dev server
after changing dependencies or Tailwind configuration.

Copy `.env.example` to `.env` for manual setup and replace its placeholders. The App Store fills these values during installation. In particular, `VITE_CLOUDGATE_WEB_APP_ID` must be the Shop website ID, not the tenant or workflow controller ID. It scopes native appearance, website settings, media and developer tools. Restart Vite after changing environment values.

Set `VITE_CLOUDGATE_API_URL` to the workflow gateway origin. `VITE_CLOUDGATE_API_ENV` selects `sbx` or `prod`, and `VITE_CLOUDGATE_API_PROJECT` selects the controller path, which defaults to `shop`. `VITE_IDP_BASE_URL`, `VITE_IDP_API_URL` and `VITE_IDP_TENANCY_NAME` configure hosted login and native APIs. For private actions, enable the app API proxy for the selected environment and grant the required IdP workflow permissions. Gateway signing credentials stay on the server.

Both builds emit `dist/`. Static hosting needs a single SPA fallback to `/index.html`, including `/admin/*`, `/pages/*` and `/checkout/return`. There is no separate `admin.html`. Vite allows Cloudgate preview hosts under `.api.cloudgate.dev`.

## Rollout settings and access

`template.json` and the Shop entry in `../apps.json` carry matching SDK `appSettings`: a light default theme, the Shop Classic palette, public website enabled and public login optional. New installs support guest browsing and checkout. The installer supplies the app name. Owners can change branding, theme and website access through SDK pages. Local manual setup needs the same settings on its linked Cloudgate web app.

The storefront reads its name, tagline, description, logo, icon, footer line and colours from native SDK settings. Its catalogue bootstrap still loads currency, shipping, contact details, announcement, cookie notice, categories and content navigation in one request. The Shop business name remains available for workflow-generated order emails. Legacy branding values in the business settings table no longer control the frontend.

Back-office access requires the native `backoffice.access` permission. Shop's custom commerce screens additionally require an Admin, Administrator or Owner role, matching the existing workflow checks. Native SDK pages use their own permission checks. Customer order history stays at `/account`; the SDK profile lives at `/account/profile`. Disabling the public website redirects visitors to the back office; requiring public login protects all storefront routes, including checkout returns.

## Commerce and media

The [workflow guide](cloudgate/README.md) describes the controller and schema. Public catalogue actions are anonymous. Cart tokens identify guest carts; signed-in calls attach the SDK bearer token. Checkout validates current prices and inventory, reserves stock and creates a hosted Wallet session. `/checkout/return?ref=…` polls the payment workflow and clears the cart only after confirmation. Payment reconciliation remains a backend workflow. The optional business `store_url` overrides the current website as the payment-return address.

Order confirmations, shipping updates and contact forwarding use standard Python SMTP configured through encrypted controller selectors. Shop keeps the customer-facing legal and information pages in its own Markdown editor; these are distinct from the SDK About page. Markdown is sanitised before rendering.

Image editors upload through `cloudgate.files` to `shop/media`; branding uses `shop/branding`. The picker reads both folders. Native SDK media deletion is wrapped with a fresh reference check covering all product images, categories, Markdown pages and appearance images, including full/thumbnail file URL variants. Unverifiable references block deletion. This is an application-side guard, not a server-enforced relationship constraint. It applies to the new SDK folders; existing image URLs continue to render.

Back-office pages subscribe to `shop-events` through the SDK WebSocket helper, using `VITE_CLOUDGATE_WS_USER` and `VITE_CLOUDGATE_WS_PASSWORD`. These credentials are included in the browser bundle. Use them only for the WebSocket channel. Events such as `order.paid`, `order.status` and `stock.adjusted` trigger fresh queries. The connection closes when the last subscriber unmounts.

## Validation

Install the [SQL Server test dependencies](../README.md#local-requirements) before running the suites.

`npm test` runs refund regression tests, real SQL Server catalogue checks, rollout metadata validation and image-reference guard tests. `npm run test:ui` starts temporary loopback servers, executes the actual Shop workflow scripts against a fresh SQL Server database, and simulates native identity, appearance, files, WebSockets and Wallet responses. It checks shared/custom routes, permissions, session refresh, settings, image uploads, public content, guest checkout, stock, customer orders, mobile layouts and theme/access settings. It sends no payments or email. Run `npx playwright install chromium` if the browser runtime is missing.

Authenticated live Cloudgate checks still require a configured Shop web app ID and session. The workflow deploy/smoke commands are described in the workflow guide and target a real tenant. Refund recovery details are in [REFUNDS.md](cloudgate/REFUNDS.md).

## Source layout

- `src/platform.js`: SDK platform configuration and media-reference guard.
- `src/App.jsx`, `src/main.jsx`: one SDK provider/router and shared CSS entry.
- `src/admin/routes.jsx`: custom commerce routes under the SDK shell.
- `src/storefront/`: public pages, cart and store context.
- `src/shared/`: domain API wrappers, role checks and commerce UI components.
- `src/sdk.css`: app-scoped mappings to SDK theme tokens.
- `cloudgate/`, `.template/`: existing workflow sources and rollout assets.

## Workflow access in 3.1

Private actions use the Cloudgate API proxy. Public actions remain unsigned. Every packaged workflow starts with an IdP permission gate. Configure the web app ID and enable its API proxy; do not put signing credentials in browser environment files. See [permissions, local setup and upgrade order](../WORKFLOW-ACCESS.md).
