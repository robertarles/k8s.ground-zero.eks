#!/usr/bin/env bats
# Unit tests for scripts/lib.sh — pure helpers, no live cluster or Floci.
# `make coverage` measures these same functions under kcov via coverage-exercise.sh.

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  unset CLUSTER_NAME AWS_DEFAULT_REGION AWS_ACCOUNT_ID AWS_ENDPOINT_URL \
        FLOCI_CONTAINER FLOCI_PORT ECR_CONTAINER ECR_PORT AWS_PROFILE_NAME
  source "$REPO/scripts/lib.sh"
}

@test "cluster default and override" {
  [ "$(cluster)" = "groundzero" ]
  run env CLUSTER_NAME=zed bash -c 'source "'"$REPO"'/scripts/lib.sh"; cluster'
  [ "$output" = "zed" ]
}

@test "aws region / account defaults" {
  [ "$(aws_region)" = "us-east-1" ]
  [ "$(aws_account)" = "000000000000" ]
}

@test "floci endpoint is loopback by default" {
  [ "$(floci_endpoint)" = "http://127.0.0.1:4566" ]
}

@test "kube_context is the cluster ARN" {
  [ "$(kube_context)" = "arn:aws:eks:us-east-1:000000000000:cluster/groundzero" ]
}

@test "aws_profile_name default and override" {
  [ "$(aws_profile_name)" = "groundzero" ]
  run env AWS_PROFILE_NAME=other bash -c 'source "'"$REPO"'/scripts/lib.sh"; aws_profile_name'
  [ "$output" = "other" ]
}

@test "eks/ecr container names" {
  [ "$(eks_container)" = "floci-eks-groundzero" ]
  [ "$(ecr_container)" = "floci-ecr-registry" ]
}

@test "ecr_registry_host matches floci repositoryUri form" {
  [ "$(ecr_registry_host)" = "000000000000.dkr.ecr.us-east-1.localhost:5100" ]
}

@test "have_cmd hit and miss" {
  run have_cmd sh; [ "$status" -eq 0 ]
  run have_cmd this-command-does-not-exist-xyz; [ "$status" -ne 0 ]
}

@test "require_cmds names the missing command" {
  run require_cmds sh this-command-does-not-exist-xyz
  [ "$status" -ne 0 ]
  [[ "$output" == *"this-command-does-not-exist-xyz"* ]]
}

@test "is_valid_port boundaries" {
  run is_valid_port 1;     [ "$status" -eq 0 ]
  run is_valid_port 65535; [ "$status" -eq 0 ]
  run is_valid_port 0;     [ "$status" -ne 0 ]
  run is_valid_port 65536; [ "$status" -ne 0 ]
  run is_valid_port abc;   [ "$status" -ne 0 ]
  run is_valid_port '';    [ "$status" -ne 0 ]
}

@test "is_safe_bind accepts specific addresses, rejects all-interfaces" {
  run is_safe_bind 127.0.0.1;   [ "$status" -eq 0 ]
  run is_safe_bind 192.168.1.5; [ "$status" -eq 0 ]
  run is_safe_bind '';          [ "$status" -ne 0 ]
  run is_safe_bind 0.0.0.0;     [ "$status" -ne 0 ]
  run is_safe_bind '*';         [ "$status" -ne 0 ]
  run is_safe_bind '::';        [ "$status" -ne 0 ]
  run is_safe_bind '[::]';      [ "$status" -ne 0 ]
}

@test "port_bind_hosts extracts published hosts, skips unpublished" {
  run bash -c 'source "'"$REPO"'/scripts/lib.sh"; printf "0.0.0.0:4566->4566/tcp, [::]:4566->4566/tcp" | port_bind_hosts | paste -sd, -'
  [ "$output" = "0.0.0.0,[::]" ]
  run bash -c 'source "'"$REPO"'/scripts/lib.sh"; printf "6443/tcp" | port_bind_hosts'
  [ "$output" = "" ]
}

@test "lsof_bind_hosts extracts listen addresses" {
  run bash -c 'source "'"$REPO"'/scripts/lib.sh"; printf "NAME\ntcp *:4566 (LISTEN)\ntcp 127.0.0.1:5100 (LISTEN)\n" | lsof_bind_hosts | paste -sd, -'
  [ "$output" = "*,127.0.0.1" ]
}

@test "is_lab_container matches floci-owned names only" {
  run is_lab_container floci;                [ "$status" -eq 0 ]
  run is_lab_container floci-eks-groundzero; [ "$status" -eq 0 ]
  run is_lab_container neo4j;                [ "$status" -ne 0 ]
}
