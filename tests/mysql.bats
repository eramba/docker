#!/usr/bin/env bats

# The MySQL configuration and init script must work by themselves: without the
# options the Compose file passes on the command line, and with any DB_USERNAME
# MySQL accepts.

setup_file() {
  local repository_root
  repository_root="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
  # Test the MySQL image the simple install actually ships.
  MYSQL_IMAGE="$(env -i PATH="$PATH" HOME="$HOME" docker compose \
    --project-directory "$repository_root" --env-file "$repository_root/.env" \
    -f "$repository_root/docker-compose.simple-install.yml" config --format json |
    jq -er '.services.mysql.image')"
  export MYSQL_IMAGE
  # Pull once here, so pull progress never ends up in a test's output.
  docker image inspect "$MYSQL_IMAGE" >/dev/null 2>&1 || docker pull --quiet "$MYSQL_IMAGE" >/dev/null
}

setup() {
  REPOSITORY_ROOT="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
  container_id=
}

teardown() {
  [ -z "$container_id" ] || docker rm -fv "$container_id" >/dev/null
}

# Starts MySQL with the repository's configuration and init script, but without
# the Compose command line. No ports are published and no network is attached.
start_mysql() {
  local db_username="$1" attempt
  container_id=$(docker run -d --network none \
    -e MYSQL_ROOT_PASSWORD=root-pw -e MYSQL_DATABASE=docker \
    -e MYSQL_USER="$db_username" -e MYSQL_PASSWORD=user-pw \
    -v "$REPOSITORY_ROOT/mysql/conf.d:/etc/mysql/conf.d:ro" \
    -v "$REPOSITORY_ROOT/mysql/entrypoint:/docker-entrypoint-initdb.d:ro" \
    "$MYSQL_IMAGE")
  # The entrypoint first runs a temporary server on port 0 for the init
  # scripts. Wait for the real one.
  for attempt in $(seq 1 120); do
    if docker logs "$container_id" 2>&1 | grep -q 'ready for connections. Version:.*port: 3306 '; then
      return 0
    fi
    [ "$(docker inspect --format '{{.State.Running}}' "$container_id")" = true ] || break
    sleep 1
  done
  docker logs "$container_id" >&2
  return 1
}

query() {
  docker exec -e MYSQL_PWD=root-pw "$container_id" mysql -u root -N -e "$1"
}

@test "custom.cnf keeps the binary log off without --disable-log-bin" {
  # log_bin takes a file name, not a boolean: "log_bin=OFF" turns the binary
  # log on and names its files OFF.000001, OFF.000002, ...
  start_mysql docker
  [ "$(query 'SELECT @@log_bin')" = 0 ]
  run docker exec "$container_id" sh -c 'ls /var/lib/mysql/OFF.* 2>/dev/null'
  [ -z "$output" ]
}

@test "grant.sh grants PROCESS to a DB_USERNAME with a hyphen" {
  start_mysql my-user
  run query "SHOW GRANTS FOR 'my-user'@'%'"
  [ "$status" -eq 0 ]
  [[ "$output" == *'GRANT PROCESS ON *.* TO `my-user`@`%`'* ]]
}
