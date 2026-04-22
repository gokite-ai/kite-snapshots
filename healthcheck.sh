#!/bin/bash
# avalanchego healthcheck: GET /ext/health, expect HTTP 200
exec 3<>/dev/tcp/localhost/9650 || exit 1
printf "GET /ext/health HTTP/1.0\r\nHost: localhost\r\nConnection: close\r\n\r\n" >&3
read -r -t 5 status_line <&3
exec 3<&-
[[ "$status_line" == *" 200 "* ]]
