#!/bin/sh
# Copy the temporary AWS credentials exported in this shell into Hermes's .env, then restart the
# gateway: it re-reads .env each turn, but Bedrock clients it already built keep the old credentials.
set -eu
set -- AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN
for v in "$@"; do
  [ -n "$(printenv "$v" || true)" ] || { echo "error: $v is not exported in this shell" >&2; exit 1; }
done
command -v hermes >/dev/null 2>&1 || { echo "error: hermes is not on PATH" >&2; exit 1; }
env_file="$(hermes config env-path)"
[ -n "$env_file" ] || { echo "error: could not get the Hermes .env path from 'hermes config env-path'" >&2; exit 1; }

# Region: this shell's env vars, else the region already saved in Hermes's .env, else the AWS
# CLI's configured region, else us-east-1 (with a warning, since Bedrock model access is per region).
region="${AWS_REGION:-${AWS_DEFAULT_REGION:-}}"
if [ -z "$region" ] && [ -f "$env_file" ]; then
  region="$(grep -E '^[[:space:]]*(export[[:space:]]+)?AWS_REGION[[:space:]]*=' "$env_file" \
    | tail -n 1 | sed 's/^[^=]*=//' | tr -d " \"'\r")"
fi
if [ -z "$region" ] && command -v aws >/dev/null 2>&1; then
  region="$(aws configure get region 2>/dev/null || true)"
fi
if [ -z "$region" ]; then
  region=us-east-1
  echo "warning: no region found; defaulting to us-east-1 (export AWS_REGION to override)" >&2
fi

mkdir -p "$(dirname "$env_file")"
tmp="$(mktemp "$env_file.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
if [ -f "$env_file" ]; then
  grep -v -E '^[[:space:]]*(export[[:space:]]+)?(AWS_REGION|AWS_DEFAULT_REGION|AWS_ACCESS_KEY_ID|AWS_SECRET_ACCESS_KEY|AWS_SESSION_TOKEN)[[:space:]]*=' "$env_file" > "$tmp" || true
fi
printf 'AWS_REGION=%s\n' "$region" >> "$tmp"
for v in "$@"; do printf '%s=%s\n' "$v" "$(printenv "$v")" >> "$tmp"; done
chmod 600 "$tmp"
mv "$tmp" "$env_file"
trap - EXIT
echo "Saved AWS credentials to $env_file"
hermes gateway restart
