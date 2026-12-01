#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
output_root="${1:-$repo_root/dist/web}"
package_version="$(sed -n 's/^version:[[:space:]]*//p' "$repo_root/pubspec.yaml" | head -n 1)"
default_version="${package_version%%+*}"
default_build="${package_version#*+}"
if [[ "$default_build" == "$package_version" ]]; then
  default_build=1
fi
client_version="${RAS_VERSION:-$default_version}"
client_build="${RAS_BUILD:-$default_build}"

cd "$repo_root"
flutter build web --release \
  --base-href /app/ \
  --dart-define="RAS_VERSION=$client_version" \
  --dart-define="RAS_BUILD=$client_build" \
  --output "$output_root/app"

cd "$repo_root/release_portal"
flutter pub get
flutter build web --release --base-href /manage/ --output "$output_root/manage"

printf 'Built client: %s/app\nBuilt manager: %s/manage\n' "$output_root" "$output_root"
