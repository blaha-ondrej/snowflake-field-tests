-- One row per query sent by MCP clients that signed in through the integration.
-- The role needs access to SNOWFLAKE.ACCOUNT_USAGE. Lag: QUERY_HISTORY ~45 min, LOGIN_HISTORY up to 2 h.

select q.query_id,
       q.start_time,
       q.user_name,
       q.role_name,
       q.warehouse_name,
       q.query_type,
       q.execution_status,
       case when q.agent_type = 'CORTEX_LITE_AGENT'       then 'sql tool'
            when q.agent_type = 'CORTEX_AGENT'            then 'agent tool'
            when q.query_tag like 'cortex-analyst-%'      then 'analyst tool'
            else 'not an MCP tool' end         as mcp_tool,
       q.session_id                            as mcp_call_id
from snowflake.account_usage.query_history q
join snowflake.account_usage.login_history l
  on l.event_id = q.authn_event_id
where l.authorizing_integration_name = 'MCP_OAUTH_SALES'
  and not (q.query_type = 'LIST_FILES'
           and q.query_text like 'LIST snow://workspace/%/.snowflake/si/skills%');
