# Who uses your Snowflake MCP server

Snowflake does not record the MCP server name in query history. These queries identify MCP traffic by the OAuth integration the client signed in with. Article: [Who is actually using your Snowflake MCP server?](https://medium.com/snowflake/who-is-actually-using-your-snowflake-mcp-server-683a6cb543d7).

![From a query to the OAuth integration](flow.png)

The key is one join:

```sql
query_history.authn_event_id = login_history.event_id
```

| File | What it returns |
|---|---|
| `01_oauth_integration.sql` | one OAuth integration per MCP server, the condition for everything else |
| `02_query_detail.sql` | one row per MCP query, with the tool that sent it |
| `03_daily_usage.sql` | integration × day × user |
| `04_monthly_summary_with_credits.sql` | 30-day summary with compute and agent credits |
| `05_mcp_share_of_work.sql` | how much of each user's work goes through MCP |
| `06_auth_methods.sql` | sign-in methods behind MCP traffic, including PAT and key pair |
| `07_cortex_analyst_requests.sql` | Cortex Analyst requests per integration |

## Limits

- PAT and key-pair sign-ins have no integration name, so files 02 to 05 do not see them.
- Cortex Search calls leave no row in query history.
- The credits per query are not the bill. They leave out the time the warehouse waits for auto-suspend.
- `QUERY_HISTORY` lags by about 45 minutes, `LOGIN_HISTORY` by up to 2 hours.
- The SQL tool needs USAGE on the warehouse in its `config.warehouse` for the role that calls it.
