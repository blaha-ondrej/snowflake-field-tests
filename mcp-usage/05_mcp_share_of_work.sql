-- Share of each MCP user's queries that goes through MCP vs. Snowsight vs. other clients, per week.

select date_trunc(week, q.start_time)::date as week,
       q.user_name,
       count(*)                                                                                as all_queries,
       count_if(l.authorizing_integration_name <> '' and l.reported_client_type = 'SQL_API')   as via_mcp,
       count_if(l.reported_client_type = 'SNOWFLAKE_UI')                                       as via_snowsight,
       count(*) - via_mcp - via_snowsight                                                      as via_other_clients,
       round(100 * via_mcp / nullif(all_queries, 0), 1)                                        as mcp_share_pct
from snowflake.account_usage.query_history q
join snowflake.account_usage.login_history l on l.event_id = q.authn_event_id
where q.start_time >= dateadd(day, -30, current_date())
  and q.user_name in (select distinct q2.user_name
                      from snowflake.account_usage.query_history q2
                      join snowflake.account_usage.login_history l2 on l2.event_id = q2.authn_event_id
                      where l2.authorizing_integration_name <> '' and l2.reported_client_type = 'SQL_API'
                        and q2.start_time >= dateadd(day, -30, current_date()))
  and not (q.query_type = 'LIST_FILES' and q.query_text like 'LIST snow://workspace/%/.snowflake/si/skills%')
group by all
order by week desc, all_queries desc;
