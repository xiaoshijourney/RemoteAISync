#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
output_directory="${1:-$repo_root/dist/web/app/beta}"
beta_host_url="${RAS_BETA_HOST_URL:-}"
beta_access_key="${RAS_BETA_ACCESS_KEY:-}"

if [[ ! "$beta_host_url" =~ ^wss://[^/]+(/ws)?/?$ ]]; then
  printf 'RAS_BETA_HOST_URL must be a WSS host URL, optionally ending in /ws.\n' >&2
  exit 2
fi

if (( ${#beta_access_key} < 32 )); then
  printf 'RAS_BETA_ACCESS_KEY must contain at least 32 characters.\n' >&2
  exit 2
fi

package_version="$(sed -n 's/^version:[[:space:]]*//p' "$repo_root/pubspec.yaml" | head -n 1)"
default_version="${package_version%%+*}"
default_build="${package_version#*+}"
if [[ "$default_build" == "$package_version" ]]; then
  default_build=1
fi
client_version="${RAS_VERSION:-$default_version}"
client_build="${RAS_BUILD:-$default_build}"

mkdir -p "$(dirname "$output_directory")"
cd "$repo_root"
flutter_output_directory="$output_directory"
case "$OSTYPE" in
  msys*|cygwin*)
    flutter_output_directory="$(cygpath -w "$output_directory")"
    export MSYS_NO_PATHCONV=1
    ;;
esac

flutter build web --release \
  --base-href=/app/beta/ \
  --dart-define="RAS_BETA_MODE=true" \
  --dart-define="RAS_BETA_HOST_URL=$beta_host_url" \
  --dart-define="RAS_BETA_ACCESS_KEY=$beta_access_key" \
  --dart-define="RAS_VERSION=$client_version" \
  --dart-define="RAS_BUILD=$client_build" \
  --output "$flutter_output_directory"

printf 'Built RemoteAISync Beta Web at %s\n' "$output_directory"
