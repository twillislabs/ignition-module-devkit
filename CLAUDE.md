# Ignition module devkit

Docker-based tooling to scaffold, build, sign and test Ignition modules. The `devkit` command is the entry point for users, who keep each module in its own repository. The `Makefile` installs it, checks this repository and offers the same steps for modules under `modules/`. Both call `scripts/`. See `README.md` for usage.

Follow `CONTRIBUTING.md` for branches, commits, checks and pull requests. In addition:

- Commit locally, then show the branch, commits, diff and check results. Wait for the user's go-ahead before every push, and again before opening a pull request.
- Never approve or merge a pull request, and do not choose reviewers.

## Where things are

- `devkit`: runs the build container with the module mounted at `/module` and this repository at `/workspace`.
- `scripts/scaffold-module.sh`: the template for new modules. `scripts/scaffold-parts.sh` adds the optional parts. The gateway decodes RPC arguments before it switches to the module's class loader, and calls the implementation by reflection, so argument types must be registered and the class must be public.
- Builds share one Gradle cache volume, which containers cannot use at the same time. `devkit` makes them take turns with a lock.
- `scripts/deploy-module.sh`, `scripts/stage-module.sh`, `scripts/gateway-entrypoint.sh`: `make deploy`. The gateway only honours `ACCEPT_MODULE_*` during first-time setup, so approvals are also written to its `data/modules.json`.
- `docker-compose.yml`: `gateway` runs Ignition 8 and `gateway-2027` runs 2027, each with its own data. Never point one at the other's version or volume.
- Java 17 or 25 is chosen from a module's `ignitionVersion`, in `devkit` (`JAVA_HOME`) and in the scaffold's `build.gradle.kts` (toolchain).
- `plugin/skills/ignition-module/`: the skill for people who write modules, published through `.claude-plugin/marketplace.json`. When you change a command, a part or a rule, change it there too, and raise the version in `plugin/.claude-plugin/plugin.json`.
- `tests/test-scripts.sh`: tests for the scripts.
- `modules/`, `gateway-modules/`, `certs/`, `tools/`: generated locally and ignored by git.
