#!/usr/bin/env bash
# Old name, kept so existing commands keep working: the setup is now
# scripts/setup.sh and runs on any Debian/Ubuntu, natively or under WSL2.
exec bash "$(dirname "${BASH_SOURCE[0]}")/setup.sh" "$@"
