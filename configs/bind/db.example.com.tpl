$TTL 300
@   IN  SOA ns1.__DOMAIN__. admin.__DOMAIN__. (
            2026120701 ; Serial
            3600       ; Refresh
            900        ; Retry
            604800     ; Expire
            300 )      ; Negative Cache TTL

@       IN  NS  ns1.__DOMAIN__.
@       IN  NS  __SLAVE_NS_HOST__.

ns1     IN  A   __VPS_IP__

@       IN  A   __VPS_IP__
@       IN  MX  10 mail.__DOMAIN__.
@       IN  TXT "v=spf1 a mx ip4:__VPS_IP__ ~all"

mail    IN  A   __VPS_IP__
webmail IN  A   __VPS_IP__
proxy   IN  A   __VPS_IP__
_dmarc  IN  TXT "v=DMARC1; p=none;"
