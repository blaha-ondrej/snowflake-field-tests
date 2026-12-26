-- Cortex Analyst requests split by integration. Replace <db.schema.semantic_view>.

select coalesce(nullif(l.authorizing_integration_name, ''), '(no integration)') as integration,
       count(*) as analyst_requests
from table(snowflake.local.cortex_analyst_requests('SEMANTIC_VIEW', '<db.schema.semantic_view>')) r
join (select distinct substr(query_tag, 16) as request_id, authn_event_id
      from snowflake.account_usage.query_history
      where query_tag like 'cortex-analyst-%') t
  on t.request_id = r.request_id
join snowflake.account_usage.login_history l
  on l.event_id = t.authn_event_id
group by 1;
