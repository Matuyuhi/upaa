#!/bin/sh
# For the usage shots of launch-screenshots.sh, which says what it answers.
read -r _; echo '{"jsonrpc":"2.0","id":1,"result":{}}'
now=$(date +%s)
read -r _; echo '{"jsonrpc":"2.0","id":2,"result":{"rateLimits":{"primary":{"usedPercent":42,"windowDurationMins":300,"resetsAt":'$((now + 7800))'},"secondary":{"usedPercent":76,"windowDurationMins":10080,"resetsAt":'$((now + 302400))'}}}}'
