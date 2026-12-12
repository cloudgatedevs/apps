# Cloudgate workflow sources

Shop workflows use Cloudgate-managed SQL Server databases and standard Python function nodes. See [the runtime contract](../../SQL-SERVER-REWRITE.md) for installation, SMTP selectors and test setup.

- schema.sql and sample-data.sql are native T-SQL. Sample records are sandbox-only.
- workflows/<route>/workflow.json defines the action and its node links.
- Python scripts validate requests and produce SQL plans; Database nodes execute the plans.
- IdP and Wallet nodes provide identity and payment operations.
- workflow_inputs.py packages ordinary workflow selectors as Python input data. It performs no service calls.
- smtp_email.py contains standard-library SMTP delivery. Credentials arrive through encrypted selectors.
- `package_refunds.py` rebuilds all local actions by default and also accepts route names as arguments.

From the Shop directory, run `npm run cloudgate:package` to refresh the installation bundle offline. Use `npm test` and `npm run test:ui` to verify it against SQL Server. Use the App Store to install or update the app and initialize its workflow permissions and proxy. The manual `deploy.py` command publishes workflows to the configured tenant and needs valid database references for that tenant. Template `FileId` values identify database mappings during import.

A Database node exposes the first result set and executes the whole batch. Write operations precede the final result SELECT. Function nodes return Python values, and Condition nodes return booleans. Request and node-output selectors are bound as data by the existing runtime. No CLR or host-service imports are used.
