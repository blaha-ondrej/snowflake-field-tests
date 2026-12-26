-- Daily overview across all MCP integrations: integration x day x user, last 30 days.
-- A call = a session, because every MCP tool call opens a new one.
-- non_tool_queries = e.g. dbt project runs started through MCP, or another client using the integration's client ID.

with mcp as (
  select q.start_time, q.user_name, q.session_id, q.execution_status,
         l.authorizing_integration_name as integration,
         case when q.agent_type = 'CORTEX_LITE_AGENT'  then 'sql tool'
              when q.agent_type = 'CORTEX_AGENT'       then 'agent tool'
              when q.query_tag like 'cortex-analyst-%' then 'analyst tool'
              else 'not an MCP tool' end as mcp_tool
  from snowflake.account_usage.query_history q
  join snowflake.account_usage.login_history l on l.event_id = q.authn_event_id
  where l.authorizing_integration_name <> ''
    and l.reported_client_type = 'SQL_API'
    and q.start_time >= dateadd(day, -30, current_date())
    and not (q.query_type = 'LIST_FILES'
             and q.query_text like 'LIST snow://workspace/%/.snowflake/si/skills%')
)
select integration,
       start_time::date                        as usage_date,
       user_name,
       count(distinct iff(mcp_tool <> 'not an MCP tool', session_id, null)) as mcp_calls,
       count_if(mcp_tool = 'sql tool')         as sql_tool_queries,
       count_if(mcp_tool = 'agent tool')       as agent_tool_queries,
       count_if(mcp_tool = 'analyst tool')     as analyst_tool_queries,
       count_if(mcp_tool = 'not an MCP tool')  as non_tool_queries,
       count_if(execution_status <> 'SUCCESS') as failed
from mcp
group by all
order by usage_date desc, integration, mcp_calls desc;
