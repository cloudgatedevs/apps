# Cloudgate POS

POS uses `@cloudgatedevs/cloudgate-client-react` 0.3 for authentication and the shared back office. One Vite SPA serves the till and back office from `index.html`. POS workflows run on managed SQL Server. Upgrading from the SQLite release requires a fresh installation. See [runtime, email and development setup](../SQL-SERVER-REWRITE.md).

| Area | Routes | Responsibility |
| --- | --- | --- |
| Cashier till | `/`, `/sales`, `/returns`, `/shift` | Barcode scanning, cart, parked sales, cash and Wallet checkout, receipts, returns, cash movements and closing shifts |
| Retail back office | `/admin`, `/admin/products`, `/admin/inventory`, `/admin/sales`, etc. | Products, categories, stock, suppliers, customers, registers, teller activity, retail reports and sales/shift detail |
| POS settings | `/admin/business` | Legal receipt identity, currency, tax, receipt text/numbering, payment methods and till rules |
| Shared back office | `/admin/appearance`, `/admin/theme`, `/admin/users`, `/admin/roles`, `/admin/media`, `/admin/analytics`, `/admin/logs`, etc. | SDK appearance, theme, identity, users/roles, media, website settings, email configuration, notifications and developer tools |
| Cashier profile | `/account/profile` | SDK profile, available to signed-in tellers without back-office access |
| Customer payment return | `/pay/done`, `/pay/cancel` | Public customer phone return; the cashier independently checks Wallet status |

The SDK requires native `backoffice.access` permission for the back office and its feature permissions for shared pages. Retail modules additionally require the POS Admin role, also checked by their workflows. Any active signed-in IdP user can use the till. “Teller activity” is the retail sales/shift history; account administration lives in the SDK Users page.

## Run and build

Use the Node.js version listed in the [local requirements](../README.md#local-requirements).

```bash
npm ci
npm run dev          # http://localhost:3001 and /admin
npm run build:dev    # sandbox build, development mode, dist/
npm run build        # production build, production mode, dist/
```

Copy `.env.example` to `.env` and replace the placeholders with your local tenant values. Keep `VITE_CLOUDGATE_API_URL` set to the workflow gateway origin and set `VITE_CLOUDGATE_WEB_APP_ID` to the POS web app ID for the selected environment. Enable that app's API proxy and grant the relevant IdP workflow permissions. The default controller path is `pos`. Use the assigned path if installation adds a suffix. Restart Vite after environment changes.

Use `.env.development` with `VITE_CLOUDGATE_API_ENV=sbx` for sandbox and `.env.production` with `VITE_CLOUDGATE_API_ENV=prod` for production. Keep the tenant, gateway, controller path and app ID aligned with the selected environment. Gateway signing credentials stay in the server-side proxy. Vite also loads `.env` and `.env.local`, so check those files for conflicting settings.

Cloudgate previews under `.api.cloudgate.dev` are allowed by Vite. Serve the generated SPA with an `index.html` fallback for `/admin/*`, till paths and `/pay/*`.

## App Store rollout

`template.json` and the POS entry in `../apps.json` carry the same version, development and production build commands, workflow package and native `appSettings` defaults. The rollout writes the selected environment's app ID, tenant, controller path and gateway settings. Defaults enable the website and require sign-in for the cashier till. Payment return pages remain public even if the website is disabled.

The POS Slate palette and compact back-office layout are native SDK settings. The till follows the same colours and appearance, including the app name/logo. Legal business details printed on receipts remain in POS settings. Browser receipts use the SDK logo; the existing receipt-email workflow and its business data remain in the workflow package.

Product photos upload through the SDK to `pos/media`; shared branding uses `pos/branding`. The app checks fresh product references (including inactive products) and native appearance before allowing deletion through its media UI. This is an app-side guard, not a transactional server-side foreign-key constraint.

## Validation

Install the [SQL Server test dependencies](../README.md#local-requirements) before running the suites.

```bash
npm test             # real SQL Server refund regressions, client recovery, media guard and rollout checks
npx playwright install chromium  # once, if Chromium is not installed
npm run test:ui      # isolated SQL Server workflows + browser SDK integration
```

The browser test starts temporary loopback servers on 3594/3595, uses a new temporary database, and shuts them down afterwards. It simulates native SDK services, identity and Wallet responses. It does not call a live tenant, charge a card or send email. Real camera hardware, receipt printers and hosted payment settlement still require testing in the configured environment.

## Backend

The `cloudgate/` directory contains the `pos_db` schema and seed, the deployer and one folder per workflow action. All POS workflows require an IdP bearer token and use the app API proxy, which signs gateway requests with a server-held key. Till actions require the declared workflow permissions and `require_teller`. Administrative actions also enforce `require_admin`. See [workflow sources](./cloudgate/README.md).

| Action | Who | Ops |
| --- | --- | --- |
| `pos-catalog` | any user | `settings`, `categories`, `products` (category, search), `lookup` (barcode, alias barcode or SKU → product + pack quantity) |
| `pos-shift` | any user | `registers`, `current`, `open` (register + float), `movement` (payin/payout/drop), `close` (counted cash → expected, difference), `summary` |
| `pos-sale` | any user | `complete` (lines + cash payments, server-priced, stock checked and written), `create` (open sale for a card payment), `hold`/`held`/`recall`/`discard`, `get` (id or reference), `recent`; refunds use `refunds` |
| `pos-payment` | any user | `start` (Wallet Payment `create` → hosted URL for the QR code), `status` (re-reads the wallet payment; completes the sale and sells the stock on success), `cancel`, `wallet-status`; refunds use `refunds` |
| `pos-receipt` | any user | `email` (receipt e-mail through Python SMTP, on a thread branch) |
| `admin-products` | admin | `list`, `get`, `create`, `update`, `set-status`, `delete` (deactivates sold products), `add-barcode`, `remove-barcode`, `barcode-owner`, `labels`, `import` (CSV rows, upsert by barcode/SKU/name), `image-refs` |
| `admin-categories`, `admin-suppliers`, `admin-registers`, `admin-customers` | admin | `list`, `create`, `update`, `delete` (+ `reorder` for categories, `get` for customers) |
| `admin-inventory` | admin | `levels`, `movements`, `adjust` (delta or new quantity, with reason), `receive` (goods received note), `receipts`, `receipt`, `count` (stock take) |
| `admin-sales` | admin | `list` (status, dates, teller, register, shift, search), `get`, `void` (open/parked); refunds use `refunds` |
| `admin-shifts` | admin | `list`, `get` (Z report with movements), `force-close` |
| `admin-tellers` | admin | `list` (derived from shifts and sales) |
| `admin-dashboard` | admin | `stats`, `by-hour`, `by-day`, `top`, `by-teller`, `by-category`, `by-method`, `recent`, `wallet-status` |
| `admin-reports` | admin | `summary`, `products`, `categories`, `tellers`, `methods`, `tax`, `z-reports` for a date range |
| `admin-settings` | admin | Read and update business settings with `get` and `set` |
| `refunds` | till or admin, subject to workflow checks | Refund history, submission, status recovery and retries |

Workflows publish small events on the Cloudgate WebSocket channel **`pos-events`** (`sale.completed`, `sale.refunded`, `stock.adjusted`). The till and back office use the channel's Basic credentials to subscribe and refetch. These credentials are included in the browser bundle. Use them only for the WebSocket channel.

## Payments

Cash is settled in one call (`pos-sale complete`) with tendered amount and change. Card payments create the sale
open, start a Cloudgate Wallet checkout for the outstanding amount and show the hosted page as a **QR code** the
customer scans with their phone (or opens on a customer-facing display); the till polls `pos-payment status` until
the wallet reports success, then the sale completes and stock is written. The customer lands on `/pay/done` or
`/pay/cancel` (the only public pages). Refunds go back to the card through the wallet.

## Project layout

```text
src/main.jsx, App.jsx, platform.js  SDK composition, routing and platform configuration
src/pos/                          cashier screens, cart, scanner, payment and receipt UI
src/admin/                        retail routes, pages and workflow services
src/shared/                       retail UI, SDK adapters, refund recovery and money helpers
cloudgate/                        existing schema, workflows, deployment and refund tests
.template/                        installable workflow/schema/sample-data package
tests/                            SDK integration, rollout and media guard checks
```

Barcode scanning uses ZXing for cameras and a keyboard-wedge hook for USB/Bluetooth scanners. Camera access requires HTTPS or localhost. Product forms, goods received and stock take retain barcode capture, CSV import and label printing.

Receipt email uses standard Python SMTP and encrypted controller selectors. Refunds use the durable `refunds` action with stable request keys and confirmed-status accounting. See [the refund workflow contract](cloudgate/REFUNDS.md).

## Workflow access in 3.1

All packaged workflows start with an IdP permission gate. Configure the web app ID and enable its API proxy. Keep gateway signing credentials on the server. See [permissions, local setup and upgrade order](../WORKFLOW-ACCESS.md).
