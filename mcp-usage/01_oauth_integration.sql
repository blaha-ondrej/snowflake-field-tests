-- One OAuth security integration per MCP server. Usage reports group by its NAME, so pick it with the report in mind.
-- Run as ACCOUNTADMIN or a role with CREATE INTEGRATION. Replace MCP_OAUTH_SALES and SALES_REPORTING.

create security integration MCP_OAUTH_SALES
  type = oauth
  oauth_client = custom
  oauth_client_type = 'CONFIDENTIAL'                                 -- client ID + secret
  oauth_redirect_uri = 'https://claude.ai/api/mcp/auth_callback'      -- Claude Desktop and claude.ai
  oauth_alternate_redirect_uris = ('http://localhost:8766/callback')  -- Claude Code
  oauth_allow_non_tls_redirect_uri = true                            -- needed for http://localhost
  oauth_issue_refresh_tokens = true
  oauth_refresh_token_validity = 7776000                             -- 90 days
  oauth_use_secondary_roles = none                                   -- the session runs under one role
  allowed_roles_list = ('SALES_REPORTING')
  enabled = true;

select system$show_oauth_client_secrets('MCP_OAUTH_SALES');          -- client ID and secret
