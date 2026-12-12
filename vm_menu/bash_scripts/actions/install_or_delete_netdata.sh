#!/bin/bash
exec bash "$(dirname -- "${BASH_SOURCE[0]}")/../cli.sh" install_or_delete_netdata "$@"
