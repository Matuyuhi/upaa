#!/bin/sh
# For the links shot of launch-screenshots.sh: a gh that answers only upaa's question about the pull requests (#490), as GitHub
# does: one whose CI passed and that waits for a review, one whose CI runs, one whose CI failed, and one merged. The
# failed one is of another repository, so each row says its repository.
[ "$1 $2" = "api graphql" ] || exit 1
run() { printf '{"name":"%s","conclusion":%s,"detailsUrl":"https://github.com/Matuyuhi/upaa/actions"},' "$1" "$2"; }
good='"SUCCESS"'
printf '{"data":{"rateLimit":{"limit":5000,"remaining":4999,"resetAt":"2026-12-23T01:00:00Z"}'
printf '%s\n' "$*" | sed -n 's/^\(p[0-9]*\): .*number: \([0-9]*\).*/\1 \2/p' | while read -r name number; do
  state=OPEN asked=0 checks=
  case "$number" in
    64) title='Keep the newest link first' state=MERGED ;;
    70) title='Make the margins of the changes panel even' asked=1 checks="$(run lint "$good")$(run unit "$good")" ;;
    71) title='Add --enter to send' checks="$(for name in lint docs unit; do run "$name" "$good"; done)$(run screens null)$(run clips null)" ;;
    72) title='Let About upaa close with Escape, as every other window of its kind does' checks="$(run lint "$good")$(run unit '"FAILURE"')" ;;
  esac
  printf ',"%s":{"pullRequest":{"title":"%s","state":"%s","reviewRequests":{"totalCount":%s},' "$name" "$title" "$state" "$asked"
  printf '"commits":{"nodes":[{"commit":{"statusCheckRollup":{"contexts":{"nodes":[%s]}}}}]}}}' "${checks%,}"
done
printf '}}'
