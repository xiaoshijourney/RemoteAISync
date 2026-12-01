#!/bin/sh
set -eu
umask 077

case "${1:-}" in
  host)
    shift
    case "${REMOTEAI_HOST_BIND_ADDRESS:-127.0.0.1}" in
      127.0.0.1|0.0.0.0) ;;
      *)
        printf '%s\n' 'Use 127.0.0.1 for Caddy or 0.0.0.0 for trusted LAN access.' >&2
        exit 2
        ;;
    esac
    if [ ! -w /workspace ]; then
      printf '%s\n' 'The host needs write access to /workspace as UID/GID 1000.' >&2
      exit 2
    fi
    set -- --mode host --project /workspace --workspace-access-root /workspace \
      --port "${REMOTEAI_HOST_PORT:-8910}" \
      --bind-address "${REMOTEAI_HOST_BIND_ADDRESS:-127.0.0.1}" \
      --persist-token --quiet-pairing-token "$@"
    if [ -n "${REMOTEAI_HOST_PUBLIC_URL:-}" ]; then
      set -- "$@" --allow-public-host --public-host-url "$REMOTEAI_HOST_PUBLIC_URL"
      if [ -n "${REMOTEAI_HOST_ALLOWED_ORIGIN:-}" ]; then
        set -- "$@" --allowed-origin "$REMOTEAI_HOST_ALLOWED_ORIGIN"
      fi
    fi
    # Dart distinguishes an unset relay variable from an empty value.
    if [ -z "${REMOTEAI_RELAY_URL:-}" ]; then
      unset REMOTEAI_RELAY_URL REMOTEAI_RELAY_ROOM REMOTEAI_RELAY_HOST_TOKEN
    fi
    ;;
  relay)
    shift
    : "${REMOTEAI_RELAY_ADMIN_TOKEN:?Set the relay admin token in .env}"
    : "${REMOTEAI_RELAY_HOST_SECRET:?Set a separate relay host secret in .env}"
    set -- --mode relay --bind-address 127.0.0.1 \
      --port "${REMOTEAI_RELAY_PORT:-8920}" --data-dir /relay-data "$@"
    ;;
esac

exec remotaisync "$@"
