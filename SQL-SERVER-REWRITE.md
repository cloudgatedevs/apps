# Marketplace 3.0

All six applications use Cloudgate-managed Microsoft SQL Server databases and standard Python workflows. This is a fresh-install release. It does not migrate data or preserve compatibility with the previous SQLite applications.

| App | Business data and workflows |
| --- | --- |
| Shop | Catalogue, variants, carts, stock reservations, checkout, orders and durable refunds |
| POS | Registers, shifts, cash/card sales, stock, receipts and durable refunds |
| Booking | Services, availability, appointment allocations, payment holds and reminders |
| Jobs | Requests, quotes, visits, invoices, attachments and recurring work |
| Academy | Courses, lessons, assessments, enrolments and certificates |
| Events | Events, ticket orders, admissions and organiser reporting |

The React apps call workflow actions through the existing SDK. IdP nodes establish identity; Python validates requests and prepares business operations; Database nodes execute native T-SQL; Wallet nodes perform payment operations. Python processes the results and returns the response.

## Runtime contract

- SQL Server **2022 or later** is required for the native JSON and scalar functions used here.
- Each bundle declares two managed SQL Server databases: Type 3, SelfHosted false. Cloudgate creates them using its existing database provisioning support. Sandbox and production have distinct references.
- The installer applies the full schema as a batch. Sample data belongs only in sandbox. Production starts with configuration and required system records.
- Python uses the standard library. There are no CLR, Python.NET, host-service imports or Cloudgate bridge calls.
- Ordinary workflow selectors supply request and prior-node values. The existing Python runtime binds selectors as data; app code must not paste untrusted text into executable source.
- SQL literals encode Unicode as UTF-16LE hex and convert it to nvarchar. SQL identifiers come from fixed application code.
- Revision updates and refund claims use transactions and SQL Server locking. Repeated provider confirmations do not apply money or stock twice.

Keep Database and Wallet operations in their native workflow nodes. A Python function must not open an application database connection or resolve a platform service.

## Catalogue and workspace queries

Jobs reads active services for its public catalogue. Academy loads published courses and their current releases, and looks up individual certificates by code. Events reads current published events and their tiers, then uses reservation totals grouped by event and tier to calculate availability.

These three apps page audit records separately from other entities. The `workspace` operation accepts an optional `audit_limit` and returns the selected activity in chronological order alongside the other records for authorised staff. Pass `next_audit_before` from the response as `audit_before` on the next request to read older activity. Use `audit_limit: 0` to skip activity. Jobs requests 30 recent entries, Academy requests 50 and Events skips activity. Omitting the limit returns up to the app's snapshot limit of recent entries.

Private workflows still use a shared write revision and a bounded snapshot of non-audit entities. The limit is 10,000 for Jobs and 20,000 each for Academy and Events. Concurrent writes can require a refresh and retry. Review non-audit record counts when planning a transfer.

## Plan a transfer from legacy SQLite

Keep the supported fresh SQL Server installation as the destination. The read-only preflight compares an exported SQLite snapshot with the selected app's current `.template/schema.sql`. Run it locally from the repository root with Python 3.12 or newer.

```powershell
python tools/sqlite_preflight.py booking 'C:\exports\booking-sandbox.sqlite'
```

Choose `shop`, `pos`, `booking`, `jobs`, `courses` for Academy, or `events`. Use a standalone backup from the intended app and environment. A backup that still has a WAL, shared-memory file, or rollback journal needs a new standalone export. The command opens only the snapshot and writes its JSON report to standard output. The report contains schema identifiers and counts. Exit code `0` means the checks found no blockers, `1` means the report found blockers, and `2` means the tool could not complete the check.

The report lists source row counts, missing tables, nonempty unmapped tables and columns, missing required values, and incompatible SQLite storage types. It checks target integer range, UTF-16 text width, decimal and timestamp precision, and the JSON document constraints in the checked-in schemas. An empty legacy `write_guard` table in Booking, Jobs, Academy, or Events can be left out of the transfer. Confirm the app and environment independently because some apps have identical table layouts.

1. Save an immutable backup and preflight report for each environment in scope. Decide what to retain as history and document a mapping or disposition for each reported blocker. Preserve links between records when retaining original IDs or remapping them.
2. Define how imported records relate to fresh system settings, tenant IdP users, and media. Review target uniqueness under the actual SQL Server collation, cross-record references, JSON fields, UTC conversion, and any financial or quantity rounding with the data owner.
3. Rehearse an approved transfer into a dedicated fresh SQL Server sandbox. Keep outbound SMTP and payment actions disabled during the rehearsal. Reconcile row counts and domain totals, then verify representative workflows. Reconcile open payments and existing provider references before allowing any workflow to act on them.
4. Agree on a cutover window, a final source snapshot, and a rollback plan before a production transfer. Compare the final inventory with the rehearsed one and preserve the original export for reconciliation.

The preflight establishes basic schema and value compatibility. A transfer still needs an approved mapping, a sandbox import, and checks of constraints and business behavior on the destination. App Store installation continues to provision a fresh database.

## Workflow email

Email uses Python's smtplib, ssl and email modules. Configure the following encrypted controller selectors separately for sandbox and production:

| Selector | Value |
| --- | --- |
| SMTP_HOST | SMTP server hostname |
| SMTP_PORT | 587 for STARTTLS, or 465 for implicit TLS |
| SMTP_SECURITY | starttls or ssl |
| SMTP_USERNAME | SMTP account, if authentication is required |
| SMTP_PASSWORD | SMTP password |
| SMTP_FROM_EMAIL | Verified sending address |
| SMTP_FROM_NAME | Display name |

The bundle creates selector definitions with blank credentials. Set them before enabling delivery workers or testing receipts. These workflow selectors are separate from the SDK's tenant SMTP administration. Credentials never belong in Vite variables or public app settings. Delivery failures retain the outbox's retry behavior and do not expose provider details.

## Local development and verification

Use Python 3.13, Node.js, Microsoft ODBC Driver 17 or 18 and a reachable SQL Server 2022 instance.

```powershell
python -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install -r requirements-test.txt
python test_support/run.py -m unittest discover -s tests
npm --prefix shop test
npm --prefix shop run test:ui
```

Repeat the npm commands for pos, booking, jobs, courses and events. Browser tests require Playwright Chromium. All payment and SMTP transports in the automated tests are mocked.

By default, SQL integration tests use Windows authentication on localhost and create CloudgateAppsTests, with an isolated schema per test. To use another dedicated test database, set CLOUDGATE_TEST_SQLSERVER to its ODBC connection string. The test login must be able to create users, schemas and tables. Use a dedicated test database.

For a persistent local preview of Booking, Jobs, Academy or Events, create a dedicated development database and set CLOUDGATE_LOCAL_SQLSERVER to its ODBC connection string. Then run npm run dev:api and npm run dev:preview in the app folder. The --data-dir option controls local media files; it is not a database path.

Run npm run cloudgate:package in each app after changing its workflow sources or schema. This rebuilds the checked-in installation bundle offline. Packaging and automated tests do not publish workflows or deploy an app. Hosted sandbox installation, configured SMTP delivery and provider payment settlement still need environment verification before production release.
