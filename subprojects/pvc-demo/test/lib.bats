#!/usr/bin/env bats
# Unit tests for the pvc-demo pure helpers. No cluster required.

setup() {
  SUBP="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  unset NS PVC STORAGE_CLASS
  source "$SUBP/scripts/lib.sh"
}

@test "defaults" {
  [ "$(pvc_ns)" = "pvc-demo" ]
  [ "$(pvc_name)" = "demo-data" ]
  [ "$(storage_class)" = "local-path" ]
}

@test "overrides" {
  run bash -c 'export NS=x PVC=y STORAGE_CLASS=z; source "'"$SUBP"'/scripts/lib.sh"; echo "$(pvc_ns)/$(pvc_name)/$(storage_class)"'
  [ "$output" = "x/y/z" ]
}
