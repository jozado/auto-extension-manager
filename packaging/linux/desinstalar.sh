#!/usr/bin/env bash
# Quita la política y el XPI. Después reinicia y desinstala el addon desde about:addons.
exec bash "$(dirname -- "${BASH_SOURCE[0]}")/instalar.sh" --uninstall "$@"
