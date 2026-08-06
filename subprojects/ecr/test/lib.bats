#!/usr/bin/env bats
# Unit tests for the ECR subproject's pure helpers. No cluster required.

setup() {
  SUBP="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  unset REPO TAG NS AWS_ACCOUNT_ID AWS_DEFAULT_REGION ECR_PORT
  source "$SUBP/scripts/lib.sh"
}

@test "repo/tag/ns defaults and overrides" {
  [ "$(ecr_repo)" = "notes-graph" ]
  [ "$(ecr_tag)" = "dev" ]
  [ "$(ecr_ns)" = "ecr-demo" ]
  run bash -c 'export REPO=svc TAG=v1 NS=x; source "'"$SUBP"'/scripts/lib.sh"; echo "$(ecr_repo):$(ecr_tag):$(ecr_ns)"'
  [ "$output" = "svc:v1:x" ]
}

@test "native ref is the AWS-style ECR URI" {
  [ "$(ecr_native_ref)" = "000000000000.dkr.ecr.us-east-1.localhost:5100/notes-graph:dev" ]
}

@test "push ref uses localhost (docker http exemption)" {
  [ "$(ecr_push_ref)" = "localhost:5100/notes-graph:dev" ]
}

@test "reuses root lib helpers" {
  [ "$(ecr_registry_host)" = "000000000000.dkr.ecr.us-east-1.localhost:5100" ]
}
