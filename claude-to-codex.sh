#!/usr/bin/env bash

source "$(dirname -- "${BASH_SOURCE[0]}")/scripts/skill-link.sh" || exit 1
manage_skill_link .claude codex-collab "$@"
