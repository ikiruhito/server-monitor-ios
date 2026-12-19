#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
GIT_SSH_COMMAND='ssh -i ~/.ssh/nekomoni-deploy -o IdentitiesOnly=yes' git fetch origin ipa-builds:refs/remotes/origin/ipa-builds >/dev/null
git show origin/ipa-builds:build-info.json
commit=$(git show origin/ipa-builds:build-info.json | python3 -c 'import json,sys; print(json.load(sys.stdin)["commit"])')
version=$(git show origin/ipa-builds:build-info.json | python3 -c 'import json,sys; print(json.load(sys.stdin)["version"])')
build=$(git show origin/ipa-builds:build-info.json | python3 -c 'import json,sys; print(json.load(sys.stdin)["build"])')
head_commit=$(git rev-parse HEAD)
if [ "$commit" = "$head_commit" ] && [ "$version" = "3.0.17" ] && [ "$build" = "23" ]; then echo CI_READY; else echo CI_NOT_READY; exit 2; fi
