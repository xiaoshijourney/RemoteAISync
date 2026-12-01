#!/bin/sh
set -eu

base_url="http://127.0.0.1:${REMOTEAI_HOST_PORT:-8910}"
case "${1:-}" in
  status)
    curl -fsS --max-time 5 "$base_url/status"
    printf '\n'
    exit
    ;;
  invite)
    method=POST
    set -- "$base_url/pairing/invite"
    ;;
  approve|reject|revoke)
    action="$1"
    device_id="${2:?Provide the device ID shown by ras-host-admin status}"
    case "$action" in
      revoke) method=DELETE; action=device ;;
      *) method=POST ;;
    esac
    set -- --url-query "id=$device_id" "$base_url/pairing/$action"
    ;;
  refresh)
    method=POST
    set -- "$base_url/agents/refresh"
    ;;
  *)
    printf '%s\n' 'Usage: ras-host-admin status|invite|approve ID|reject ID|revoke ID|refresh' >&2
    exit 2
    ;;
esac

token="$(cat /workspace/.remoteaisync/dev-pairing-token)"
printf 'x-remoteaisync-token: %s\n' "$token" |
  curl -fsS --max-time 30 -X "$method" -H @- "$@"
printf '\n'
