# Nest

Nest is a Flutter web starter for a fictional household in Cloudgate Sandbox. Try planning a week, assigning chores, importing sports dates, packing a kit and practising with a question deck. The sample family on the welcome page runs in memory. Reloading clears sample edits. Signed-in families share a plan stored by the workflows.

![Nest welcome screen](./banner.png)

## Create your own copy

Choose **Nest** under **Lifestyle** in the starter picker and select **Sandbox**. Use the App Store source for a new product. The picker can also give you Launcher instructions. Review the installation terms and resource changes before confirming creation.

- Cloudgate copies the `nest/` folder from [cloudgatedevs/apps on main](https://github.com/cloudgatedevs/apps/tree/main/nest). The resulting workspace has its own source. Later edits to this repository do not automatically update it.
- The installer assigns a web app ID and HTTPS origin, imports a workflow project with an empty managed SQL Server database and renders `.env.development` from [public placeholders](./.env.example). An existing `nest` controller can cause a suffix such as `nest-2`. Always use the assigned path.
- Installation configures the server-side app proxy, its restricted key and missing default app-role permissions for User, Contributor and Admin. Role definitions are tenant-wide. Check existing denials and custom roles. See [workflows and setup](./.template/README.md) for the three operations and database scope.
- Product creation leaves workflow drafts for review. Use the product's Sandbox testing and release controls to advance the workflows and web build. The separate one-step **App Store rollout** can publish automatically. Use dedicated test identities and fictional content. A Sandbox address can be reachable by other people.
- Require Cloudgate IdP, the allocated app origin as an allowed return address, a working app proxy, Sandbox workflows and the Flutter web build runtime. Confirm the tenant's signup policy before testing registration. Never put keys, tokens or credentials in the source, browser settings or a prompt.

## Build contract

The copied folder is the project root. If inspecting the whole monorepo, use the `nest` subdirectory. A plain Git checkout alone does not provision workflows, issue a proxy key or render the installation settings. Never point it at a different app's services.

The public starter supports **Sandbox only**. Keep custom URLs, direct workflow bindings and any production configuration in your separate workspace. Each new copy uses its own assigned Sandbox settings.

| Setting | Value |
| --- | --- |
| Install | `npm ci` with the included lockfile and development dependencies |
| Sandbox starter build | `npm run build:starter` |
| Output | `dist/` under the project root |
| Toolchain | Node.js 24, Flutter 3.50.4, Dart 3.14.4, cached pub dependencies |
| Client | @cloudgatedevs/cloudgate-client 0.9.0 |

The build reads the eight required installation fields and an optional MCP URL in `.env.development`. It requires the hosted Cloudgate Hub, a matching tenant API and gateway, the generated Cloudgate app origin, a Sandbox app ID and the allocated Nest controller. Missing or unresolved required settings stop the build. The starter rejects production builds. The developer server reports readiness only. Check sign-in at the assigned top-level HTTPS address.

Run `npm test` with the locked dependencies available for offline SDK, callback, boundary and packaging checks. Run `python -B -m unittest discover -s backend-tests -v` for the template and script checks. From this directory, `npm run cloudgate:package` regenerates the workflow template after editing the source scripts. These checks use synthetic inputs and do not execute SQL or sign in to Cloudgate.

### Existing Git-linked apps

Use a separate checkout per direct-workflow target. From `<clone>/nest` run `npm run build:dev` for Sandbox or `npm run build` for Production. Both write to `dist/`. Keep the App Store starter on `npm run build:starter`.

Place public bindings in `nest-profiles/<clone>.env` beside the checkouts. Put the reviewed SHA-256 in `nest-profiles/<clone>.sha256` as 64 lowercase hexadecimal digits, two spaces and the filename `<clone>.env`. See the [fictional fixtures](./tool/fiction.mjs) for the fields. Keep both files outside Git and restrict write access. Never include credentials. A renamed clone needs its own reviewed pair.

## Try the family flow

1. Use one dedicated tester account to create a fictional household. Add a second profile and make a test invitation. Keep the invitation private.
2. In a separate browser profile, sign in with a different test account. Review the household and linked profile before joining. Confirm both testers can see the same plan.
3. Assign a task, complete it in the second browser and refresh the first. Check the update and its author. Switching calendar views changes the filter. The signed-in account remains the actor.
4. In **Family → Assistant prompts**, choose ChatGPT or Claude. **Manual import** works without an account connection. **Connect via MCP** gives setup instructions for a separately configured server. Review suggestions in the family inbox before confirming dates.
5. Check sign-out and removal of the second account. Confirm subsequent access is denied. Review and delete test data according to your tenant's retention policy.

Only the pending return marker is kept in browser session storage. The Hub's ordinary query callback is consumed and removed from the address bar. Tokens stay in memory, so reloading can require a new sign-in. Avoid recording callback URLs in logs. Household members share plans, lists, pictures, study material added to the plan and family feedback. File parsing runs in the browser. Sharing imported content writes it to the household. Calendar reminders are in-app while the planner is open. This web example has no native distribution, mail transport or preconfigured AI connector.

## Browser notifications

In a signed-in household, open **Family → Browser notifications**. This checks the Cloudgate push configuration for the current hostname and environment and the current browser subscription. It does not ask permission or register a device. **Push service configured** means Cloudgate returned a usable public application key. It does not confirm that a notification was delivered. On iOS, use the installed Home Screen web app.

**Turn on notifications** asks the browser for permission and registers a subscription for this account. **Turn off notifications** unsubscribes this browser. The app also attempts cleanup on sign-out. Turn alerts off before sharing a device. A failed network request can leave a server-side record until expiry. The app stores an opaque account marker and registration time in local storage. It does not put tokens or subscription keys there. After 90 days, re-enable alerts to renew.

The bell opens **Family inbox → Cloudgate alerts**. Its number counts unread messages for the signed-in Cloudgate account across apps in the same tenant and environment. A separate dot indicates family activity. Changing the viewed family member does not change the inbox. Opening an individual alert marks that one message as read across devices. If Cloudgate cannot confirm the read, use **Mark as read** in that alert to retry. Opening the list or tapping a generic push leaves unread messages alone. The planner never saves these private messages in the shared household.

The three IdP requests are `notifications/unread-count`, `notifications/list` (20 at a time) and `notifications/read` for a returned ID. They use the current signed-in account. Alert titles and bodies are plain text and the app ignores supplied links. The bell refreshes at launch, on resume, on opening the inbox and every minute in the foreground. Use **Refresh alerts** to reload an open list. Scheduled calendar reminders remain in-app.

On iPhone, open the site in Safari, choose **Share → Add to Home Screen**, keep **Open as Web App** on if shown, then opt in from that icon. Enable badges in iOS notification settings. The dedicated `/nest-push.js` worker under `/nest-alerts/` displays generic alerts and asks the OS to open Nest’s own start URL on a cold launch. When several planner windows respond, it prefers the standalone one. The OS controls the final destination. A cold launch can require sign-in again. Reopen the web app after upgrades so Nest can check for a new worker. Existing subscriptions keep their scope.

While Nest is closed, each generic push increments a best-effort Home Screen count on supported devices. Only the number is stored in the worker’s origin-local badge cache. Missed or delayed pushes and reads on other devices can make it temporarily inaccurate. The signed-in unread count replaces this estimate on refresh. Turning off notifications or signing out requests badge removal. No bearer token, message text or subscription is sent to the worker by the page.

Cloudgate servers with managed Web Push supply a public VAPID key shared by the tenant's apps in the selected environment. Cloudgate verifies the app origin automatically. Older servers require an operator-configured key for each host. Never put a signing key or subscription secret into a Nest build. Use **App Notifications → One app user** or an authorized **IdP Notification** workflow in the matching environment. Pick the user once, with no app selection.

For a live test, use an isolated test identity with no unrelated devices. A Cloudgate notification may reach other apps for the same account and environment. Send only to that account, verify the browser alert and click, then turn alerts off and check that another notification does not display. Never include credentials or private family details. The automated tests simulate these services without live permissions, credentials or recipients.

## Optional Sandbox MCP setup

The starter installs only the household workflows. The [assistant examples](./.template/optional/) are separate. Before enabling setup instructions, verify that the Sandbox server has private, sign-in-required tools named `nest_agenda` and `nest_suggest` for **this installation’s household data**. Check the full list of tools to which users will grant access. Prefer a dedicated toolset if the default URL exposes unrelated tools.

Copy the exact Sandbox URL from **Cloudgate Hub → API MCP → Connect AI**. Add `VITE_NEST_MCP_URL` to the installation’s `.env.development` and rebuild with `npm run build:starter`. The following example uses a fictional tenant and toolset.

```dotenv
VITE_NEST_MCP_URL=https://fictional.mcp.cloudgate.dev/sbx/nest-family
```

The build accepts the current tenant’s `/sbx` URL or a single toolset under it. Omit the field to leave setup unconfigured. The public URL is displayed in Flutter. It neither grants access nor adds a network destination for the browser. Never enter a token or an invitation code.

1. Open **Family → Assistant prompts → Connect via MCP** and copy the server URL.
2. In [ChatGPT Plugins](https://chatgpt.com/plugins), choose **+ → Add custom MCP server**. Create and install the Nest plugin, then select it with **@** in a new chat. See [OpenAI’s connection guide](https://developers.openai.com/api/docs/guides/custom-mcp-server).
3. Alternatively, in [Claude Connectors](https://claude.ai/customize/connectors), use **Add → Add custom connector** or **Custom → Web**. Add and connect Nest, then enable it for the chat. See [Claude’s connection guide](https://support.claude.com/en/articles/11175166-get-started-with-custom-connectors-using-remote-mcp).
4. In either client, use the URL exactly as given. Choose OAuth and automatic registration (DCR) if prompted. Sign in with the same dedicated test account as Nest and review the permissions. Workspace policy may require administrator setup.
5. Use **Check calendar** to verify a known fictional date. **Suggest a date** asks for confirmation before submitting a pending item. Approve it in Nest and check the calendar again. Pasting text alone cannot authorize a connection.

Run `flutter test --no-pub` in a prepared checkout to test registration and family creation with simulated services and the unconfigured setup. Repeat with `flutter test --no-pub --dart-define=NEST_MCP_URL=https://fictional.mcp.cloudgate.dev/sbx/nest-family` to exercise both providers’ clipboard flows. These tests do not sign in to external accounts.

## Attribution

Preserve the font licenses in [assets](./assets/), [supplemental web notices](./licenses/web-additions.txt), Flutter-generated notices and the SDK and PDF.js licenses copied into the web output. The compact web build includes Nest Han, Nest Numerals, Outfit, Noto Color Emoji, Noto Naskh Arabic, Roboto and tree-shaken Material Icons. The banner shows the included Nest artwork. Check branding, third-party rights and the final distribution before republishing a derivative.
