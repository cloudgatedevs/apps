# App Store workflow access (3.1)

All six apps use `@cloudgatedevs/cloudgate-client-react` 0.3.0 and its core client
0.8.0. Private actions use Cloudgate's app API proxy. The browser sends the current
IdP bearer token; the proxy signs the gateway request using a server-held key.

## Public and private actions

Public catalogues and existing guest journeys remain unsigned gateway actions.
Each app declares an explicit public route list; a failed private request never
falls back to a public/direct request. Keep `VITE_CLOUDGATE_API_URL` set to the
normal workflow gateway host, and set the tenant, controller, environment and web
app ID from Cloudgate's local settings. Do not add API keys or secrets to Vite
environment files. Native SDK requests still use `VITE_IDP_API_URL`.

| App | Public actions |
| --- | --- |
| Shop | Catalogue, pages, payment readiness, cart, guest checkout/payment status, contact and newsletter |
| POS | None; the till requires sign-in. Payment return pages remain accessible. |
| Booking | Catalogue, availability, quotes, guest reservations and changes, waitlist, checkout/payment status |
| Jobs, Academy, Events | Catalogue (including the existing public preview/certificate operations) |

Booking uses separate private `booking-account` and `booking-admin` workflows.
Its public `booking` workflow rejects account and administration operations.
Guest booking access tokens, cart identifiers and existing ownership checks still
apply to guest records; making an action public does not expose all records.

## Permissions

Every workflow starts with `IdPAuthorize` and requires
`apps.<app-id>.<action-route>` for signed-in callers, for example
`apps.shop.admin-orders`. `template.json` → `workflowAccess.permissions` lists the
complete route, permission key, default roles, public status and scheduled status.
The same definitions are included in `apps.json`.

The installer adds these keys to the existing User, Contributor and Admin app
roles. Missing keys receive the declared defaults; existing values, including
explicit `false`, are preserved. Customer permissions do not grant back-office
access. Custom roles must be assigned the appropriate app permissions by the
owner in App Roles. Permissions are tenant app-role settings, shared by sandbox
and production, while proxy keys are separate for each environment.

Route permissions are the first gate. Existing domain checks still restrict
customer records, assigned jobs/courses/events, admin operations and refunds.
Mixed customer/staff routes retain those operation-level checks; permission to
call a route does not grant every operation on it.

Public entry nodes explicitly allow anonymous callers. Cloudgate checks their
permission for signed-in callers; anonymous users have no role permissions and
can only use the existing public/guest behavior. Private and scheduled entries
do not allow anonymous requests. Trusted Cloudgate schedules use the engine's
scheduled-execution scope and receive an anonymous identity placeholder, never a
fabricated admin user. Existing scheduler-only guards remain in place.

## Installation and upgrade order

1. Deploy the backend containing App Store workflow-access initialization and the
   API proxy. The engine must support trusted scheduled execution through IdP gates.
2. Publish this app catalogue/source release, then install or update each app and
   environment through the App Store. Existing workflow/data release approvals remain.
3. The installer validates the entry gates, adds missing role permission defaults,
   creates a restricted server-side key for the app's private actions and enables
   its proxy. SDK workflow setup performs the same initialization. Existing proxy
   bindings and blocked key scopes are retained; an intentionally disabled proxy
   must be enabled before updating. A custom proxy key must cover the new private
   actions, including Booking's two new routes.
4. Updates remove old browser signing variables from the selected Vite environment
   and its local/common overrides while preserving the sibling deployment's mode
   file. Once all old builds have been replaced, retire their old browser-exposed
   keys separately. The update does not revoke credentials that another app may use.

For a manual local run, use the app's real Cloudgate web app ID, enable its API
proxy for the selected environment, import the packaged workflows, and grant the
declared app-role permissions. Allow the local origin in the tenant's origin
settings. The public demo/preview servers remain isolated simulations.

## Verification

`npm run cloudgate:package` regenerates each app's bundle offline. From this repo,
run `node --test tests/workflow-proxy.test.mjs` for the real SDK transport contract
and `python test_support/run.py -m unittest discover -s tests` for bundle, SQL
Server and payment regressions. Each app also has `npm test`, `npm run build` and
`npm run test:ui`. Browser tests simulate native IdP/proxy services and payment
providers; they do not prove a tenant's hosted credentials, permissions or release
configuration. Verify those in the chosen sandbox after deployment.
