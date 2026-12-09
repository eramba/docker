#!/usr/bin/env bats

# A checkout on Windows (Docker Desktop, WSL) changes files the containers run:
# git converts line endings to CRLF, the executable bit is lost and Docker shows
# bind-mounted files as world-writable. The simple install must still start.

setup_file() {
  local repository_root
  repository_root="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
  for image in mysql eramba; do
    local name
    name=$(awk -v service="  $image:" '$0 == service { found = 1 } found && $1 == "image:" { print $2; exit }' \
      "$repository_root/docker-compose.simple-install.yml")
    docker image inspect "$name" >/dev/null 2>&1 || docker pull --quiet "$name" >/dev/null
  done
}

setup() {
  REPOSITORY_ROOT="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"

  run env -i PATH="$PATH" HOME="$HOME" docker compose \
    --project-directory "$REPOSITORY_ROOT" \
    --env-file "$REPOSITORY_ROOT/.env" \
    -f "$REPOSITORY_ROOT/docker-compose.simple-install.yml" \
    config --format json

  [ "$status" -eq 0 ]
  COMPOSE_CONFIG="$output"
}

# Runs a service the way Compose does: its image, entrypoint ("$$" unescaped
# as Compose does) and the given
# bind mount, with the given command instead of the service's command.
run_service() {
  local service="$1" mount="$2"
  shift 2
  local image entrypoint=()
  image=$(jq -r --arg s "$service" '.services[$s].image' <<<"$COMPOSE_CONFIG")
  # NUL-separated, because an entrypoint part can span several lines.
  while IFS= read -r -d '' part; do entrypoint+=("$part"); done \
    < <(jq -j --arg s "$service" '.services[$s].entrypoint // [] | .[] | gsub("\\$\\$"; "$") + "\u0000"' <<<"$COMPOSE_CONFIG")

  local args=(--rm --network none -v "$mount")
  if [ "${#entrypoint[@]}" -gt 0 ]; then
    args+=(--entrypoint "${entrypoint[0]}")
    run docker run "${args[@]}" "$image" "${entrypoint[@]:1}" "$@"
  else
    run docker run "${args[@]}" "$image" "$@"
  fi
}

# Target of the service's bind mount whose source ends with the given path.
mount_target() {
  jq -r --arg s "$1" --arg p "$2" \
    '.services[$s].volumes[] | select(.type == "bind" and (.source | endswith($p))) | .target' <<<"$COMPOSE_CONFIG"
}

# Bind mount of a copy of mysql/ for the given repository path. Works whether
# Compose mounts mysql/ as a whole or only the given subdirectory.
mysql_mount() {
  local copy="$1" path="$2" target
  target=$(mount_target mysql /mysql)
  if [ -n "$target" ]; then
    printf '%s:%s' "$copy" "$target"
  else
    printf '%s%s:%s' "$copy" "${path#/mysql}" "$(mount_target mysql "$path")"
  fi
}

@test "files the containers run keep LF line endings in every checkout" {
  for file in .env Caddyfile crontab/crontab docker-cron-entrypoint.sh \
    mysql/conf.d/custom.cnf mysql/entrypoint/grant.sh apache/vhost-ssl.conf; do
    [ "$(git -C "$REPOSITORY_ROOT" check-attr eol -- "$file")" = "$file: eol: lf" ]
  done
}

@test "cron starts when its entrypoint script lost the executable bit" {
  cp "$REPOSITORY_ROOT/docker-cron-entrypoint.sh" "$BATS_TEST_TMPDIR/entrypoint.sh"
  chmod 0644 "$BATS_TEST_TMPDIR/entrypoint.sh"

  run_service cron "$BATS_TEST_TMPDIR/entrypoint.sh:$(mount_target cron /docker-cron-entrypoint.sh)" \
    sh -c 'echo cron-started'
  [ "$status" -eq 0 ]
  [ "${lines[${#lines[@]}-1]}" = "cron-started" ]
}

@test "MySQL applies custom.cnf when Docker shows it as world-writable" {
  cp -R "$REPOSITORY_ROOT/mysql" "$BATS_TEST_TMPDIR/mysql"
  chmod 0777 "$BATS_TEST_TMPDIR/mysql/conf.d"
  chmod 0666 "$BATS_TEST_TMPDIR/mysql/conf.d/custom.cnf"

  # "--verbose --help" prints the effective settings without starting a server.
  run_service mysql "$(mysql_mount "$BATS_TEST_TMPDIR/mysql" /mysql/conf.d)" \
    mysqld --verbose --help
  [ "$status" -eq 0 ]
  grep -Eq '^sql-mode +NO_ENGINE_SUBSTITUTION$' <<<"$output"
  grep -Eq '^max-allowed-packet +134217728$' <<<"$output"
}

@test "MySQL runs the init scripts when they lost the executable bit" {
  cp -R "$REPOSITORY_ROOT/mysql" "$BATS_TEST_TMPDIR/mysql"
  chmod 0666 "$BATS_TEST_TMPDIR/mysql/entrypoint/grant.sh"

  run_service mysql "$(mysql_mount "$BATS_TEST_TMPDIR/mysql" /mysql/entrypoint)" \
    stat -c '%a' /docker-entrypoint-initdb.d/grant.sh
  [ "$status" -eq 0 ]
  # The mode, not "test -x": root passes "test -x" on some Docker Desktop mounts
  # even though running the script then fails with "Permission denied".
  [ "${lines[${#lines[@]}-1]}" = "755" ]
}
