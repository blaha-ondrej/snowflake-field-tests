# Snowflake field tests

Code behind my articles about new Snowflake features. Each folder has the setup, the scripts and the numbers I measured, so you can run the same test on your own account.

| Folder | Question | Article |
|---|---|---|
| [`decision-benchmark`](decision-benchmark) | How accurate is Snowflake Decision, and how much can you automate with it? | [I tested Snowflake Decision](https://medium.com/snowflake/i-tested-snowflake-decision-opus-level-accuracy-at-under-1-of-the-cost-a9931c36da4d) |
| [`postgres-mirroring`](postgres-mirroring) | How fresh, how expensive and how safe is Snowflake Postgres mirroring? | [I benchmarked Snowflake Postgres mirroring for two days](https://medium.com/snowflake/i-benchmarked-snowflake-postgres-mirroring-for-two-days-here-are-the-numbers-b50eba22b8de) |
| [`mcp-usage`](mcp-usage) | Who uses your Snowflake MCP server, and how much? | [Who is actually using your Snowflake MCP server?](https://medium.com/snowflake/who-is-actually-using-your-snowflake-mcp-server-683a6cb543d7) |

## Before you run anything

- The tests create billable objects (warehouses, a Postgres instance, AI function calls). Use a test account, set a resource monitor and run the cleanup script at the end. Resource monitors do not stop AI credits or serverless tasks.
- Credentials are read from a `.env` file outside the repository. Each folder has an `.env.example`.
- The numbers come from one account in October to December 2026. These features change quickly, so expect different results.

This is personal work, not an official Snowflake project. The code is under the [MIT licence](LICENSE).
