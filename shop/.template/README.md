# Cloudgate Shop workflow bundle

The App Store imports this payload to create the shop's backend on a tenant. From the Shop directory, run `npm run cloudgate:package` after changing workflow sources or schema. This regenerates the local bundle offline.

| File | Purpose |
| --- | --- |
| `workflow-template.json` | The `shop` controller bundle with its endpoints, nodes and scripts, the sandbox and production SQL Server databases, and the `shop-events` WebSocket channel. The installer sets a new password for the channel. |
| `schema.sql` | Tables, indexes, settings and system-page seeds. Applied to both databases. |
| `sample-data.sql` | Demo categories, products, variants and opening stock. Applied to the sandbox database only. |

The App Store imports and publishes the workflows, configures workflow permissions and the app API proxy, and renders `.env.development` for sandbox or `.env.production` for production before it builds and publishes the app. See [the rollout contract](../../WORKFLOW-ACCESS.md#installation-and-upgrade-order).
