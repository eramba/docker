#!/usr/bin/env bats

setup() {
  REPOSITORY_ROOT="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
}

# Git on Windows converts line endings to CRLF by default (core.autocrlf=true).
# The containers run these files on Linux, where CRLF breaks them.
@test "files the containers run keep LF line endings in every checkout" {
  for file in .env Caddyfile crontab/crontab docker-cron-entrypoint.sh \
    mysql/conf.d/custom.cnf mysql/entrypoint/grant.sh apache/vhost-ssl.conf; do
    [ "$(git -C "$REPOSITORY_ROOT" check-attr eol -- "$file")" = "$file: eol: lf" ]
  done
}
