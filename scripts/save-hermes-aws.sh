#!/bin/sh
# Copy the temporary AWS credentials exported in this shell into Hermes's .env, then restart the
# gateway: it re-reads .env each turn, but Bedrock clients it already built keep the old credentials.
set -eu
region="${AWS_REGION:-${AWS_DEFAULT_REGION:-}}"
[ -n "$region" ] || { echo "error: neither AWS_REGION nor AWS_DEFAULT_REGION is exported in this shell" >&2; exit 1; }
set -- AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN
for v in "$@"; do
  [ -n "$(printenv "$v" || true)" ] || { echo "error: $v is not exported in this shell" >&2; exit 1; }
done
env_file="$(hermes config env-path)"
tmp="$(mktemp "$env_file.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
if [ -f "$env_file" ]; then
  grep -v -E '^(export )?(AWS_REGION|AWS_DEFAULT_REGION|AWS_ACCESS_KEY_ID|AWS_SECRET_ACCESS_KEY|AWS_SESSION_TOKEN)=' "$env_file" > "$tmp" || true
fi
printf 'AWS_REGION=%s\n' "$region" >> "$tmp"
for v in "$@"; do printf '%s=%s\n' "$v" "$(printenv "$v")" >> "$tmp"; done
chmod 600 "$tmp"
mv "$tmp" "$env_file"
trap - EXIT
echo "Saved AWS credentials to $env_file"
hermes gateway restart
