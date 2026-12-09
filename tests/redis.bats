#!/usr/bin/env bats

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

@test "Redis keeps its data in a named volume, not a new anonymous one per container" {
  [ "$(jq -r '[.services.redis.volumes[]? | select(.target == "/data") | .type + ":" + .source] | join(",")' <<<"$COMPOSE_CONFIG")" = "volume:redis-data" ]
  [ "$(jq -r '.volumes | has("redis-data")' <<<"$COMPOSE_CONFIG")" = "true" ]
}
