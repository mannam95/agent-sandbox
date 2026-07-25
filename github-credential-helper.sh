#!/bin/sh
# Git credential helper for github.com. Used with `credential.useHttpPath =
# true`, so git also sends the repo path (owner/repo.git) with the request.
# Fine-grained PATs are scoped to one owner (a user account or a single org)
# at a time, so multi-org setups need one token per owner — this picks the
# right one out of $GITHUB_TOKENS (a JSON object mapping owner -> token) by
# matching the path's first segment. Falls back to $GITHUB_TOKEN for
# single-token setups.

owner=""
while IFS='=' read -r key value; do
	case "$key" in
	path) owner=${value%%/*} ;;
	esac
done

[ "$1" = "get" ] || exit 0

token=""
if [ -n "$GITHUB_TOKENS" ] && [ -n "$owner" ]; then
	token=$(printf '%s' "$GITHUB_TOKENS" | jq -r --arg o "$owner" '.[$o] // empty')
fi
[ -n "$token" ] || token=$GITHUB_TOKEN

echo "username=x-access-token"
echo "password=$token"
