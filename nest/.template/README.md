# Nest Sandbox workflows

The starter imports `workflow-template.json`. Its three actions each start with a required Cloudgate IdP permission check. They receive the numeric ID of the signed-in user and a trusted Sandbox request context. The SQL uses that ID for membership checks. Viewing a different profile leaves the signed-in actor unchanged.

| Method | Action | Permission | Purpose |
| --- | --- | --- | --- |
| GET | `state` | `apps.nest.state` | Read the caller’s household or report no membership. |
| POST | `household` | `apps.nest.household` | Create, join, leave or manage invitations. |
| POST | `save` | `apps.nest.save` | Save the household plan at the expected revision. |

Use the controller path allocated by Cloudgate. The preferred name is `nest`. The installer can allocate a different name if it is taken. Calls go through the app’s Sandbox API proxy with the signed-in user's IdP token. Keep signing keys on the server.

Installing the starter requests one new managed SQL Server database with an empty schema defined in `schema.sql`. There are no production database bindings, seed rows, mail settings or credentials. Cloudgate’s installer initializes missing permissions for User, Contributor and Admin and configures the proxy. Review the resulting role grants, proxy scope and database binding before allowing testers to use the app. Use fictional data only.

## Update the template

Edit the scripts in `workers/` or the schema file. Run these commands from the Nest directory with Python 3.10 or newer.

```sh
python -B .template/package.py
python -B -m unittest discover -s backend-tests -v
```

The generator is local and deterministic. Template reference IDs are placeholders. Cloudgate remaps them during import. Node market identifiers select Cloudgate’s built-in IdP, Python and database nodes.

Tests exercise the packaged graph, selectors, validation and response shapes with fictional rows. They inspect SQL as text. Verify database provisioning, revision conflicts, membership enforcement and cross-account sync separately in an isolated Sandbox.

## Optional assistant examples

`optional/` contains only example source. The installed template exposes no assistant actions. A Cloudgate API MCP connection requires separate server configuration, authentication, scope review and user consent.

The `scripts('agenda')` and `scripts('suggest')` helpers in `package.py` render examples for review. Each needs its own private action with mandatory numeric IdP authentication, the same Sandbox membership database and an authenticated mapped request context. Keep both actions outside the app proxy’s three permissions. No issuer, server address, registration, grant or tool mapping is included.

- `agenda` takes `day` and optional `through` in YYYY-MM-DD format, for up to seven local calendar dates. It returns at most 25 confirmed household events per page. Use the returned `nextOffset` and `revision` together to request the next page. Treat a conflict as a request to start over.
- `suggest` takes `title`, `day` and local `time` in HH:mm format. Optional fields are `who`, `kind`, `place` and `note`. A pending item needs family review before appearing as a confirmed event. Duplicate checks in this example follow the target SQL collation. Verify case, accent and emoji comparisons against the client before using it.

Before connecting any assistant, test denial for signed-out and non-member callers, separation across households, pending review, approval and read-back, and revocation. Use a separate consenting test identity. Never put a token or invitation code in an assistant prompt.
