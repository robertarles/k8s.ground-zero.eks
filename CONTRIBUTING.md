# CONTRIBUTING

## Makefile is the driver

This project exposes a consistent Make interface.
Targets may wrap native tooling (for example, `make build` may run `npm run build`, `go build`, `cargo build`, etc.);
The Makefile specifies the interface and required results, not the tools used to produce them.

## `subprojects/` vs `cluster-infra/`

Two categories of Makefile-driven module, both under the same SDLC contract
(`help`/`test`/`status`/`info` as applicable) but different in kind:

- `subprojects/` — deployable workloads and training: things you're here to
  learn or exercise (e.g. `ecr`'s ECR-primitive training, `neo4j`'s
  GitOps-deployed cluster).
- `cluster-infra/` — lab-only Bootstrap infra that stands in for a platform
  team that doesn't exist in this lab (e.g. `elbv2`'s ALB emulation,
  `gitops`'s ArgoCD+Gitea bootstrap). Nothing here is meant to travel into a
  real deployment — a real platform already has its own equivalent.

When adding a new module, ask "is this something you deploy/learn, or
infrastructure everything else leans on" to place it correctly.

## Lab info: `status` vs `info`

Every subproject Makefile that manages a live, network-reachable, or
credentialed resource must expose two targets, not one:

- `status` — health/liveness only (pods, sync state, target health). Safe
  to run repeatedly or in a `watch` loop; must never print secrets.
- `info` — connection info: URLs, ports, and default credentials needed to
  actually use the thing. Degrade gracefully (an actionable checklist, not
  a crash) when the resource isn't reachable yet.

Splitting these keeps `status` safe to run constantly without echoing
credentials into terminal scrollback on every check. The repo root's
`make info` fans out to every subproject exposing an `info` target, for a
single "everything reachable in this lab" dump — no extra wiring needed
beyond adding the target.

## Testing standards

Testing and code coverage are part of the SDLC and are driven through the Makefile.

### Makefile is the test and coverage driver

Required targets:

- `make test` — runs the test suite.
- `make coverage` — runs tests with coverage measurement.

### Gates

- `make test` MUST fail the build when any test fails.
- `make coverage` MUST fail the build when total code coverage, including branches,
  is below 90%.

### Required output formats

Outputs are specified by result format, not by tool:

- Test results MUST be emitted as JUnit XML.
- Coverage MUST be emitted in lcov format.
- HTML versions of test and coverage output are optional but recommended.

### Output locations

- Test output: `./reports/testing/`
- Coverage output: `./reports/coverage/`

`./reports/` is generated output and MUST be gitignored.

### HTML index (optional)

If HTML output is produced, a `./reports/index.html` will be created that links to the available test and coverage HTML reports.
When `./reports/index.html` present it should be simple and professional, with clear labels describing each linked report's purpose.
