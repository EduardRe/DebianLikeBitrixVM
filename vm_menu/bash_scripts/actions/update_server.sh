#!/bin/bash
exec bash "$(dirname -- "${BASH_SOURCE[0]}")/../cli.sh" update_server "$@"
