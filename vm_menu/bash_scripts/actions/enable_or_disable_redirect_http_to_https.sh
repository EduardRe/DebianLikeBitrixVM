#!/bin/bash
exec bash "$(dirname -- "${BASH_SOURCE[0]}")/../cli.sh" enable_or_disable_redirect_http_to_https "$@"
