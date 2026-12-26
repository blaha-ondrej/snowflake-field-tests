-- 30-day summary per integration: users, days, calls, query compute credits and agent LLM credits.
-- query_compute_credits comes from QUERY_ATTRIBUTION_HISTORY (lag up to 8 h) and leaves out idle warehouse time,
-- so it is NOT the bill. On a dedicated XS warehouse with 60 s auto-suspend it covered 3.6 % of the billed credits.

with mcp as (
  select q.query_id, q.start_time, q.user_name, q.session_id, q.agent_type, q.query_tag,
         l.authorizing_integration_name as integration
  from snowflake.account_usage.query_history q
  join snowflake.account_usage.login_history l on l.event_id = q.authn_event_id
  where l.authorizing_integration_name <> ''
    and l.reported_client_type = 'SQL_API'
    and q.start_time >= dateadd(day, -30, current_date())
    and not (q.query_type = 'LIST_FILES' and q.query_text like 'LIST snow://workspace/%/.snowflake/si/skills%')
),
agent_calls as (
  select distinct integration, substr(query_tag, 14) as request_id
  from mcp where agent_type = 'CORTEX_AGENT' and query_tag like 'cortex-agent-%'
),
llm as (
  select a.integration, sum(u.token_credits) as agent_llm_credits
  from agent_calls a
  join snowflake.account_usage.cortex_agent_usage_history u on u.request_id = a.request_id
  group by 1
)
select m.integration,
       count(distinct m.user_name)                                            as users,
       count(distinct m.start_time::date)                                     as active_days,
       count(distinct iff(coalesce(m.agent_type, '') <> '' or m.query_tag like 'cortex-analyst-%', m.session_id, null)) as mcp_calls,
       count(distinct iff(m.agent_type = 'CORTEX_AGENT', m.session_id, null)) as agent_calls,
       count(*)                                                               as queries,
       round(sum(qa.credits_attributed_compute), 4)                           as query_compute_credits,
       round(any_value(l.agent_llm_credits), 4)                               as agent_llm_credits,
       min(m.start_time)::date                                                as first_day,
       max(m.start_time)::date                                                as last_day
from mcp m
left join snowflake.account_usage.query_attribution_history qa on qa.query_id = m.query_id
left join llm l on l.integration = m.integration
group by m.integration
order by mcp_calls desc;
