#!/bin/sh
# Save the AWS credentials exported in this shell into the Amazon Bedrock section of Hermes's .env,
# then restart the gateway: it re-reads .env each turn, but Bedrock clients it already built keep
# the old credentials.
#
# Credentials: AWS_ACCESS_KEY_ID + AWS_SECRET_ACCESS_KEY (+ AWS_SESSION_TOKEN for temporary ones),
# or AWS_PROFILE naming a profile in ~/.aws. Only the one in use is written; the other is removed,
# because botocore prefers keys over AWS_PROFILE and stale keys would silently win.
set -eu
model=us.anthropic.claude-sonnet-4-6

if [ -n "${AWS_ACCESS_KEY_ID:-}" ] || [ -n "${AWS_SECRET_ACCESS_KEY:-}" ]; then
  [ -n "${AWS_ACCESS_KEY_ID:-}" ] || { echo "error: AWS_SECRET_ACCESS_KEY is exported but AWS_ACCESS_KEY_ID is not" >&2; exit 1; }
  [ -n "${AWS_SECRET_ACCESS_KEY:-}" ] || { echo "error: AWS_ACCESS_KEY_ID is exported but AWS_SECRET_ACCESS_KEY is not" >&2; exit 1; }
  mode=keys
elif [ -n "${AWS_PROFILE:-}" ]; then
  mode=profile
  if command -v aws >/dev/null 2>&1 && ! aws configure list-profiles 2>/dev/null | grep -qxF "$AWS_PROFILE"; then
    echo "error: AWS_PROFILE=$AWS_PROFILE is not a profile in your AWS config (see 'aws configure list-profiles')" >&2
    exit 1
  fi
else
  echo "error: export AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY (plus AWS_SESSION_TOKEN), or AWS_PROFILE, in this shell first" >&2
  exit 1
fi

command -v hermes >/dev/null 2>&1 || { echo "error: hermes is not on PATH" >&2; exit 1; }
env_file="$(hermes config env-path)"
[ -n "$env_file" ] || { echo "error: could not get the Hermes .env path from 'hermes config env-path'" >&2; exit 1; }

# Region: this shell's env vars, else the region already saved in Hermes's .env, else the AWS
# CLI's configured region, else us-east-1 (with a warning, since Bedrock model access is per region).
# With AWS_PROFILE, that profile's own region goes before the saved one, which may be left over
# from other credentials.
aws_region() { command -v aws >/dev/null 2>&1 && aws configure get region 2>/dev/null || true; }
saved_region() {
  [ -f "$env_file" ] || return 0
  grep -E '^[[:space:]]*(export[[:space:]]+)?AWS_REGION[[:space:]]*=' "$env_file" \
    | tail -n 1 | sed 's/^[^=]*=//' | tr -d " \"'\r"
}
region="${AWS_REGION:-${AWS_DEFAULT_REGION:-}}"
if [ "$mode" = profile ]; then
  [ -n "$region" ] || region="$(aws_region)"
  [ -n "$region" ] || region="$(saved_region)"
else
  [ -n "$region" ] || region="$(saved_region)"
  [ -n "$region" ] || region="$(aws_region)"
fi
if [ -z "$region" ]; then
  region=us-east-1
  echo "warning: no region found; defaulting to us-east-1 (export AWS_REGION to override)" >&2
fi
case "$region" in
  us-*) ;;
  *) echo "warning: region $region is outside the US; the us. inference profile for $model only works from a US region" >&2 ;;
esac

mkdir -p "$(dirname "$env_file")"
tmp="$(mktemp "$env_file.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
if [ -f "$env_file" ]; then
  # Keep everything except the AWS settings this script owns and its own section banner (wherever
  # they are, so a rerun replaces the section instead of adding another), minus trailing blank lines
  # and the extra blank line a removed block would leave behind.
  awk '
    { line[NR] = $0 }
    END {
      for (i = 1; i <= NR; i++) {
        if (line[i] ~ /^# LLM PROVIDER \(Amazon Bedrock\)/) {
          drop[i] = 1
          if (i > 1 && line[i-1] ~ /^# =+\r?$/) drop[i-1] = 1
          if (i < NR && line[i+1] ~ /^# =+\r?$/) drop[i+1] = 1
        }
        if (line[i] ~ /^# Written by save-hermes-aws/) drop[i] = 1
        if (line[i] ~ /^[[:space:]]*(export[[:space:]]+)?AWS_(REGION|DEFAULT_REGION|ACCESS_KEY_ID|SECRET_ACCESS_KEY|SESSION_TOKEN|PROFILE)[[:space:]]*=/) drop[i] = 1
      }
      last = 0
      for (i = 1; i <= NR; i++) if (!drop[i] && line[i] !~ /^[[:space:]]*$/) last = i
      prev_blank = 0; dropped = 0
      for (i = 1; i <= last; i++) {
        if (drop[i]) { dropped = 1; continue }
        blank = (line[i] ~ /^[[:space:]]*$/)
        if (blank && prev_blank && dropped) continue
        print line[i]; prev_blank = blank; dropped = 0
      }
    }' "$env_file" > "$tmp"
  [ -s "$tmp" ] && echo >> "$tmp"
  if grep -qE '^[[:space:]]*(export[[:space:]]+)?AWS_BEARER_TOKEN_BEDROCK[[:space:]]*=[[:space:]]*[^[:space:]]' "$tmp"; then
    echo "warning: AWS_BEARER_TOKEN_BEDROCK is set in $env_file and takes priority over these credentials; remove it to use them" >&2
  fi
fi
{
  echo '# ============================================================================='
  echo '# LLM PROVIDER (Amazon Bedrock)'
  echo '# ============================================================================='
  echo '# Written by save-hermes-aws. Rerun it to refresh expired credentials.'
  printf 'AWS_REGION=%s\n' "$region"
  if [ "$mode" = keys ]; then
    printf 'AWS_ACCESS_KEY_ID=%s\n' "$AWS_ACCESS_KEY_ID"
    printf 'AWS_SECRET_ACCESS_KEY=%s\n' "$AWS_SECRET_ACCESS_KEY"
    [ -z "${AWS_SESSION_TOKEN:-}" ] || printf 'AWS_SESSION_TOKEN=%s\n' "$AWS_SESSION_TOKEN"
  else
    printf 'AWS_PROFILE=%s\n' "$AWS_PROFILE"
  fi
} >> "$tmp"
chmod 600 "$tmp"
mv "$tmp" "$env_file"
trap - EXIT
# The desktop chat picker lists Bedrock only when Hermes counts it as explicitly configured, and
# AWS_PROFILE alone doesn't count; bedrock.region does. It also overrides AWS_REGION, so keep it in sync.
hermes config set bedrock.region "$region" >/dev/null
hermes config set model.provider bedrock >/dev/null
hermes config set model.default "$model" >/dev/null
if [ "$mode" = keys ]; then
  echo "Saved AWS credentials to $env_file (region $region, model $model)"
else
  echo "Saved AWS profile '$AWS_PROFILE' to $env_file (region $region, model $model)"
fi
# --detach: without an installed gateway service, restart would otherwise run the new gateway in
# this terminal, and closing the window would stop it.
hermes gateway restart --detach
