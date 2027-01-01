# Cloudgate Apps

These starter apps include working examples for the [Cloudgate](https://cloudgate.dev) **App Store**.
See [app templates](https://github.com/cloudgatedevs/app-templates) for project skeletons.

Check each app's supported environments before installing. Creating a product from a starter
gives you a workspace where you can review workflow drafts before release. The separate
**App Store rollout** checks tenant requirements, records accepted terms, imports resources,
builds the app and can publish it to a live URL. Even a Sandbox URL can be publicly reachable.

| App | Folder | What it is | Requirements |
| --- | --- | --- | --- |
| [Cloudgate Shop](./shop/) | [`shop/`](./shop/) | Online store with hosted card checkout through Cloudgate Wallet and a full back office. | Wallet, IdP, WebSockets |
| [Cloudgate POS](./pos/) | [`pos/`](./pos/) | Registers, cash and card sales, shifts, stock and receipts. | Wallet, IdP, WebSockets |
| [Cloudgate Booking](./booking/) | [`booking/`](./booking/) | Service appointments, staff and room scheduling, paid booking confirmation, customer management and a studio back office. | Wallet, IdP |
| [Cloudgate Jobs](./jobs/) | [`jobs/`](./jobs/) | Service requests, quotes, job visits, invoices and a customer/staff workspace with custom branding and media. [Live app](https://jobs.app.cloudgate.dev/). | Wallet, IdP |
| [Cloudgate Academy](./courses/) | [`courses/`](./courses/) | Courses, assessments, certificates and a premium learner portal with an instructor/admin back office. [Live app](https://academy.app.cloudgate.dev/). | Wallet, IdP |
| [Cloudgate Events](./events/) | [`events/`](./events/) | Event discovery, ticket sales, QR admission and an organiser workspace with shared Cloudgate services. [Live app](https://events.app.cloudgate.dev/). | Wallet, IdP |
| [Field Notes](./field-notes/) | [`field-notes/`](./field-notes/) | Illustrated reading prompts, saved favourites, an inbox and optional Web Push. | IdP |
| [Nest](./nest/) | [`nest/`](./nest/) | Flutter web family planner with shared calendars, reminders, checklists and study decks. | Sandbox only, IdP, Flutter builder |

An app only appears in the store once it is listed in [`apps.json`](./apps.json).

The Nest, Field Notes, Shop and POS cards have separate icons next to their banners. Edit each app’s root icon.svg and run `node tools/render-starter-icons.mjs` with Shop’s installed Playwright and Chromium. Keep the catalog icon URL in sync with template.json. The files in public/ belong to the installed apps and can have separate branding.

## Inbox and Web Push

The seven React apps include an authenticated Cloudgate inbox. A reader in Field Notes opens **Profile**. In Shop, Booking, Jobs, Academy and Events, use **Inbox & alerts** from the signed-in orders, account, learning or tickets page. POS has a bell in the till header. Staff can also open **Inbox & alerts** in the back office.

1. Serve the built app from its own HTTPS origin. Serve `/sw.js`, the manifest and icons directly. For local sandbox testing, use a built preview at `http://localhost:<port>` with that origin in the tenant allowlist. The development server skips worker registration.
2. Enable the Cloudgate Web Push provider for the tenant, environment and exact hostname. The API holds the VAPID private key and supplies its public key to the signed-in app. Never include signing material in Vite variables. The inbox remains usable without a configured provider.
3. Sign in with a sandbox account, select **Turn on alerts** and grant permission. On iPhone or iPad, launch the Home Screen app first. Close the app tab and send an inbox message to that user through **App Notifications** in the matching sandbox.
4. The alert shows generic text. Open it to read the message in the authenticated inbox. Verify **Turn off alerts** and sign-out. Enabling alerts again requires explicit consent.

A message can reach several opted-in apps for the same tenant, environment and user. Domain events only send alerts when the corresponding workflow sends a Cloudgate IdP notification.

Cloudgate extracts a single app directory per installation. Edit the shared React SDK integration in Shop, then run `node tools/sync-web-push.mjs` from the repo root to update POS, Booking, Jobs, Academy and Events. The catalogue tests check parity. Run `node tests/web-push.browser.mjs` after installing app dependencies and Playwright Chromium. Field Notes uses the customer template SDK and has its own browser checks.

## Anatomy of an app

```
<app>/
  template.json                  # the same object as its apps.json entry (kept in sync)
  icon.png, icon.svg             # optional 192px picker mark and its SVG source
  banner.png                     # catalogue image, 11:5, captured from the running app
  .env.example                   # {{placeholders}} the roll-out fills for the tenant and environment
  .template/workflow-template.json   # the controller exported as a template bundle
  .template/schema.sql           # applied to every database the bundle creates
  .template/sample-data.sql      # optional sample data for Sandbox only
  src/ or lib/, package.json …   # app source and build scripts
```

Use `build.devBuildCommand` for Sandbox and `build.buildCommand` for apps that support Production.
Both write to `build.outputDir`. The Nest starter supports Sandbox only.

### Manifest fields beyond a skeleton template

| Field | Purpose |
| --- | --- |
| `category`, `version`, `features[]` | Card content. |
| `adminPath` | Back-office path appended to the live URL on the result screen. |
| `requirements[]` | `wallet`, `idp`, `websockets`: drives the readiness checks. |
| `environments[]` | `sandbox` and/or `production`. |
| `terms` | `{ version, url, summary[] }`: must be accepted; the version is recorded on the install. |
| `compliance[]` | `{ key, label, text, environment }` checkboxes; `environment` is `sandbox`, `production` or `all`. |
| `build` | `installCommand`, `buildCommand` (production), `devBuildCommand` (sandbox, e.g. `npm run build:dev` = Vite development mode) and `outputDir`. |
| `workflows` | `projectPath` (controller path, suffixed when taken), `file`, `schema`, `sampleData`. |
| `appSettings` | Initial native SDK branding, theme and public-site settings; see below. |

### Native SDK defaults

Keep `appSettings` identical in `template.json` and the `apps.json` entry. It uses the SDK's
appearance keys and **string values**, including `"true"` / `"false"` for website switches:

```json
"appSettings": {
  "app_tagline": "Bookings and appointments",
  "theme_mode": "light",
  "theme_density": "flex",
  "theme_primary": "#4f46e5",
  "theme_secondary": "#7c3aed",
  "enable_public_website": "true",
  "require_public_website_login": "false"
}
```

Supported settings include `app_name`, `app_tagline`, `app_description`, absolute HTTP(S)
`app_logo_url` / `app_icon_url` / `app_url`, `support_email`, `footer_note`, `theme_mode`
(`light`, `dark`, `system`), `theme_density` (`wide`, `content`, `compact`, `flex`), and the seven
hex colours `theme_primary`, `theme_secondary`, `theme_neutral`, `theme_success`, `theme_warning`,
`theme_danger`, `theme_info`. `theme_custom_palette` is the SDK's JSON string containing a
`name` and all seven `colors`. Website switches are `enable_public_website` and
`require_public_website_login`. Unknown keys or invalid values fail readiness before rollout.

Defaults are saved to Cloudgate's native configuration store before the build is queued, scoped
to the target tenant, web app and environment. Omit `app_name` to use the owner's app name;
omit `app_url` to use the deployment URL. Missing keys use SDK defaults. Existing saved settings
always win: updates and retries never replace branding or reopen a disabled public website.
Updating an older app initializes these defaults only if it has no native settings yet.
Production has its own defaults and settings; it does not copy sandbox customizations.

These are public presentation/access settings, not credentials or tenant-wide switches.
IdP registration, allowed return URLs, Wallet and business policies retain their separate setup.
This contract requires the backend release supporting `appSettings`; older servers ignore it.

### Workflow access

Field Notes uses built-in IdP services and ships an empty workflow project list. It has no custom controller, database, payment or workflow signing requirements. The installer still checks the tenant’s API key validation setting.

The six React workflow apps use `@cloudgatedevs/cloudgate-client-react` 0.3 and IdP permission gates. The browser sends its IdP bearer token to the app API proxy for private actions. The proxy holds the gateway signing key on the server. See [workflow access and upgrade steps](./WORKFLOW-ACCESS.md).

Nest uses the core Cloudgate client and a Sandbox proxy scoped to three household routes. It has a family activity feed and foreground reminders. See [Nest setup](./nest/README.md) for its Flutter build and testing instructions.

### Environment files

Each rollout renders **`.env.development`** for sandbox (`sbx`) or **`.env.production`** for production (`prod`) from `.env.example`, preserving the other environment's file. For React apps the sandbox `build:dev` script uses Vite's development mode. The production `build` script uses production mode. Keep the web app ID, gateway slot and controller path aligned in each file. For a connected local run of a workflow app, enable the app API proxy for the selected environment and use its web app ID and [tenant origin settings](./WORKFLOW-ACCESS.md#installation-and-upgrade-order).

### `.env.example` placeholders

All apps use `{{hubUrl}}`, `{{apiUrl}}`, `{{workflowGatewayUrl}}`, `{{tenancyName}}`, `{{environment}}` (`sbx` or `prod`), `{{projectPath}}` (the installed controller path) and `{{webAppId}}` (the selected environment's web app ID). Nest reads `{{appBaseUrl}}` as its sign-in return origin. Booking also uses `{{idpReturnUrl}}` for the customer sign-in return. Shop and POS use `{{wsPassword}}` for their browser WebSocket channel. Workflow signing keys belong in the server-side proxy configuration.

## Local requirements

For Nest, follow the [Flutter build contract](./nest/README.md#build-contract). Its Sandbox build uses Node.js 24, Flutter 3.50.4, Dart 3.14.4 and cached pub dependencies.

For the React apps, use Node.js 20.19 or newer in the 20.x line, or Node.js 22.12 or newer. Run `npm ci` from the app folder to install the locked frontend dependencies. Local SQL-backed previews and tests use Python 3.13, Microsoft ODBC Driver 17 or 18 and SQL Server 2022 or later. Install Python test dependencies from the repository root with `python -m pip install -r requirements-test.txt`. Set `CLOUDGATE_LOCAL_SQLSERVER` for a dedicated preview database or see the [test database and browser setup](./SQL-SERVER-REWRITE.md#local-development-and-verification).

## Packaging an app

For apps with custom workflows, regenerate the installation bundle from the app folder after changing workflow sources or schema.

```bash
npm run cloudgate:package
```

The command runs offline. Publish an installation or update separately through the App Store. For React apps, to refresh the catalogue image, run `npm run banner` with Playwright Chromium installed. The script's source varies by app. For example, with Events running on its standard port, use `npm run banner -- http://localhost:3006/`. The POS script uses a static till mock-up by default.

Serve production builds as static files from `build.outputDir` with an `index.html` fallback for app routes.

## Version 3.0 installation

The move from SQLite to managed Microsoft SQL Server in 3.0 requires a fresh installation. See [the SQL Server installation and test guide](SQL-SERVER-REWRITE.md).

## Workflow email

Workflow email uses standard Python SMTP with encrypted controller selectors. Configure SMTP_HOST, SMTP_PORT, SMTP_SECURITY, SMTP_USERNAME, SMTP_PASSWORD, SMTP_FROM_EMAIL and SMTP_FROM_NAME for each environment before sending email. These are separate from SDK SMTP administration.
