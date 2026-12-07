server_host = 127.0.0.1
search_base = ou=People,__BASE_DN__
version = 3
query_filter = (&(objectClass=inetOrgPerson)(mail=%s))
result_attribute = uid
result_format = __DOMAIN__/%s/
