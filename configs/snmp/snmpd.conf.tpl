sysLocation    VPS Infrastructure
sysContact     admin@__DOMAIN__
sysServices    72

master  agentx
agentaddress  127.0.0.1,[::1]

view   tzview  included  .1.3.6.1.2.1.1
view   tzview  included  .1.3.6.1.2.1.25
view   tzview  included  .1.3.6.1.4.1.2021

rocommunity  __SNMP_COMMUNITY__  127.0.0.1  -V tzview
rocommunity6 __SNMP_COMMUNITY__  ::1        -V tzview
