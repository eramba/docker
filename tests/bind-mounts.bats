#!/usr/bin/env bats

setup() {
  REPOSITORY_ROOT="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
}

@test "every file or folder the Compose files bind-mount exists in the repository" {
  for files in docker-compose.simple-install.yml \
    docker-compose.simple-install.yml:docker-compose.simple-install.enterprise.yml; do
    run env -i PATH="$PATH" HOME="$HOME" COMPOSE_FILE="$files" docker compose \
      --project-directory "$REPOSITORY_ROOT" --env-file "$REPOSITORY_ROOT/.env" \
      config --format json
    [ "$status" -eq 0 ]
    while IFS= read -r source; do
      [ -e "$source" ] || { echo "missing bind mount source: $source"; return 1; }
    done < <(jq -r '.services[].volumes[]? | select(.type == "bind") | .source' <<<"$output")
  done
}

@test "the cron container does not mount .env" {
  run env -i PATH="$PATH" HOME="$HOME" docker compose \
    --project-directory "$REPOSITORY_ROOT" --env-file "$REPOSITORY_ROOT/.env" \
    -f "$REPOSITORY_ROOT/docker-compose.simple-install.yml" config --format json
  [ "$status" -eq 0 ]
  # Cron jobs read the container environment (docker-cron-entrypoint.sh), not .env.
  [ "$(jq -r '[.services.cron.volumes[] | select(.target == "/var/www/docker.env")] | length' <<<"$output")" -eq 0 ]
}
