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
| Sandbox build | `npm run build:dev` |
| Output | `dist/` under the project root |
| Toolchain | Node.js 24, Flutter 3.50.4, Dart 3.14.4, cached pub dependencies |
| Client | @cloudgatedevs/cloudgate-client 0.9.0 |

The build reads only the eight rendered fields in `.env.development`. It requires the hosted Cloudgate Hub, a matching tenant API and gateway, the generated Cloudgate app origin, a Sandbox app ID and the allocated Nest controller. Missing or unresolved settings stop the build. The production command deliberately fails. The developer server reports readiness only. Check sign-in at the assigned top-level HTTPS address.

Run `npm test` with the locked dependencies available for offline SDK, callback, boundary and packaging checks. Run `python -B -m unittest discover -s backend-tests -v` for the template and script checks. From this directory, `npm run cloudgate:package` regenerates the workflow template after editing the source scripts. These checks use synthetic inputs and do not execute SQL or sign in to Cloudgate.

## Try the family flow

1. Use one dedicated tester account to create a fictional household. Add a second profile and make a test invitation. Keep the invitation private.
2. In a separate browser profile, sign in with a different test account. Review the household and linked profile before joining. Confirm both testers can see the same plan.
3. Assign a task, complete it in the second browser and refresh the first. Check the update and its author. Switching calendar views changes the filter. The signed-in account remains the actor.
4. Use **Family → Assistant prompts** for copy-and-paste instructions for ChatGPT or Claude. Review generated content in Nest before confirming dates. Connecting a live assistant requires separate, reviewed setup. The [optional examples](./.template/optional/) are outside the installed workflow graph.
5. Check sign-out and removal of the second account. Confirm subsequent access is denied. Review and delete test data according to your tenant's retention policy.

Only the pending return marker is kept in browser session storage. The Hub's ordinary query callback is consumed and removed from the address bar. Tokens stay in memory, so reloading can require a new sign-in. Avoid recording callback URLs in logs. Household members share plans, lists, pictures, study material added to the plan and family feedback. File parsing runs in the browser. Sharing imported content writes it to the household. Reminders are in-app while the planner is open. This web example has no native app distribution, push delivery, mail transport or preconfigured AI connector.

## Attribution

Preserve the font licenses in [assets](./assets/), [supplemental web notices](./licenses/web-additions.txt), Flutter-generated notices and the SDK and PDF.js licenses copied into the web output. The compact web build includes Nest Han, Nest Numerals, Outfit, Noto Color Emoji, Noto Naskh Arabic, Roboto and tree-shaken Material Icons. The banner shows the included Nest artwork. Check branding, third-party rights and the final distribution before republishing a derivative.
