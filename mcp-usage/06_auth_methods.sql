-- Which sign-in methods carry MCP traffic today. PAT and key-pair sign-ins have no integration name,
-- so the integration-based reports do not see them. Also includes Cortex Code and Snowflake Intelligence.

select l.first_authentication_factor                as auth_method,
       nullif(l.authorizing_integration_name, '')   as oauth_integration,
       c.name                                       as credential_name,
       q.agent_type,
       count(*)                                     as queries,
       count(distinct q.user_name)                  as users
from snowflake.account_usage.query_history q
join snowflake.account_usage.login_history l on l.event_id = q.authn_event_id
left join snowflake.account_usage.credentials c
  on c.credential_id::string = l.first_authentication_factor_id
where q.agent_type in ('CORTEX_LITE_AGENT', 'CORTEX_AGENT')
  and l.reported_client_type = 'SQL_API'
  and q.start_time >= dateadd(day, -30, current_timestamp())
group by all
order by queries desc;
