# Ignition module devkit

Create, build and test [Ignition](https://inductiveautomation.com/) modules without installing Java or Gradle. Everything runs in Docker, and each module stays in its own folder and its own repository.

```bash
devkit new my-module     # create a module
cd my-module
devkit deploy            # build it and load it on a local test gateway
```

## Install

You need Docker with Compose v2, `git`, `make`, `curl` and `openssl`, on Linux, macOS or WSL.

```bash
git clone https://github.com/twillislabs/ignition-module-devkit
cd ignition-module-devkit
make install
```

This links the `devkit` command into `~/.local/bin`. If your shell does not find it, add that folder to your `PATH`. To update the devkit, run `git pull && make dev-build` in this folder.

## Your first module

**1. Create it**, in any folder outside the devkit:

```bash
devkit new my-module --id com.acme.mymodule --name "My Module"
cd my-module
git init
```

The first run also builds the build container, so it takes longer.

**2. Deploy it:**

```bash
devkit deploy
```

This builds the module, starts the test gateway and waits until the module is running. If it does not start, you see the errors from the gateway's log.

**3. Look at it.** Open <http://localhost:18088> and sign in as `admin` with the password `password`. The new module is in the gateway's module list. It does nothing yet.

**4. Make it do something.** Edit `gateway/src/main/java/.../MyModuleGatewayHook.java`. Its `startup` method runs when the gateway starts the module. Run `devkit deploy` again to see the change.

The [Ignition SDK guide](https://www.sdk-docs.inductiveautomation.com/) and [example modules](https://github.com/inductiveautomation/ignition-sdk-examples) show what a module can do.

## Commands

Run these anywhere inside a module's folder:

| Command | What it does |
|---|---|
| `devkit build` | Build the module into `build/` |
| `devkit deploy` | Build it and load it on the test gateway |
| `devkit undeploy` | Remove it from the test gateway |
| `devkit sign` | Build and sign it, for other gateways |
| `devkit gradle <arguments>` | Run any Gradle task |
| `devkit shell` | Open a shell in the build container |

And these from any folder:

| Command | What it does |
|---|---|
| `devkit new <folder>` | Create a module; `devkit help` lists the options |
| `devkit cert` | Create the signing certificate, or show the one you have |
| `devkit gateway start`, `stop` or `logs` | Control the Ignition 8 test gateway; add `2027` for the other one |

## What is in a module

| Path | Purpose |
|---|---|
| `gradle.properties` | ID, name, version, license and minimum Ignition version |
| `build.gradle.kts` | Build settings, including which class Ignition starts |
| `gateway/` | Code that runs on the gateway |
| `common/` | Code shared between scopes |
| `designer/` | Code that runs in the Designer (with `--with designer`, `perspective` or `scripting`) |
| `web/` | TypeScript for the browser (with `--with perspective` or `gateway-page`) |
| `gradlew` | Gradle wrapper, so the module builds with only Java (17, or 25 for Ignition 2027) and no devkit |

Vision client code has to be added by hand.

## Parts you can add

Choose them when you create the module, separated by commas:

```bash
devkit new my-module --with scripting,gateway-page
```

| Part | What you get | Ignition |
|---|---|---|
| `designer` | A hook for code that runs in the Designer | 8.1 and later |
| `perspective` | A Perspective component named **Hello** that shows a text | 8.1 and later |
| `scripting` | A scripting function, `system.mymodule.greet(name)`, for the gateway, Perspective and the Designer | 8.3 and later |
| `gateway-page` | A page in the gateway's web interface, under **Home**, that calls the gateway | 8.3 and later |

`perspective` and `scripting` include `designer`. After `devkit deploy`, restart the Designer if it was open: it only loads modules when it starts.

### Scripting functions

| File | Purpose |
|---|---|
| `common/.../MyModuleScriptModule.java` | The functions that scripts see. Everything public in it is visible |
| `common/.../MyModuleScriptModule.properties` | Their descriptions, for autocomplete |
| `common/.../MyModuleRpc.java` | What the functions ask the gateway to do |
| `gateway/.../MyModuleRpcImpl.java` | The code that does it |

To add a function, add it to all four. In the Designer, the call travels to the gateway, so the function has the same access everywhere. If it sends or returns a type of your own, register that type in `MyModuleRpc.java`; otherwise the Designer reports "Unexpected status code: 500".

### Gateway page

| File | Purpose |
|---|---|
| `web/src/page/HelloPage.tsx` | The page |
| `web/src/page/api.ts` | Calls the module's routes, with the token that the gateway requires |
| `gateway/.../MyModuleRoutes.java` | The routes, and the permission each one needs |

The gateway hook decides where the page is in the menu, and who sees it. The example requires permission to change the gateway, because Ignition only accepts `GET` routes with less.

### Perspective component

You find **Hello** on the Perspective component palette, under your module's name.

A component has three parts that must agree:

| File | Purpose |
|---|---|
| `web/src/Hello.tsx` | Draws it in the browser |
| `common/src/main/resources/hello.props.json` | Its properties, as shown in the Designer |
| `common/.../HelloComponent.java` | Its ID, name and place on the palette |

To add another one, copy these three, give it a new ID, and register it in `web/src/index.ts` and in the gateway and Designer hooks.

If you change `ignitionVersion` later, also change the version of `@inductiveautomation/perspective-client` in `web/package.json`: `2.1.x` for Ignition 8.1.x, `2.3.x` for 8.3.x, and the same number for 2027.

### Web code

For `perspective` and `gateway-page`, the build checks and bundles the TypeScript in `web/`. It downloads Node.js itself, so the first build takes longer. Commit `web/package-lock.json`, which that build creates.

## The Ignition version

New modules use Ignition **8.3.11** unless you say otherwise:

```bash
devkit new my-module --ignition 2027     # the devkit's 2027 version
devkit new my-module --ignition 8.3.6    # any exact version
```

The version is `ignitionVersion` in the module's `gradle.properties`, and you can change it there later. The devkit picks the matching Java version and test gateway from it:

| Ignition | Java | Test gateway | Status |
|---|---|---|---|
| 2027 | 25 | <http://localhost:18089>, `2027.2.0-beta5` | Works with the beta |
| 8.3 | 17 | <http://localhost:18088>, `8.3.11` | Supported |
| 8.1 | 17 | Set `IGNITION_VERSION` (below) | Modules build. After the gateway's first start, approve deployed modules in its web UI |

A module does not load on a gateway older than its `ignitionVersion`, so build for the oldest version you support.

**Ignition 2027 needs its own build.** It refuses every module built for Ignition 8, although 2027 is the newer version. To support both, build the same source twice: once with an 8.x `ignitionVersion` and once with a 2027 one. Both builds write to the same file in `build/`, so copy the first one elsewhere before you make the second.

To change the devkit's versions, run `cp .env.example .env` in the devkit folder and edit `IGNITION_VERSION` or `IGNITION_2027_VERSION`. A gateway upgrades its data when it starts with a newer version, and cannot go back to an older one.

## Install a module on another gateway

```bash
devkit sign
```

If you have no signing certificate yet, this helps you create one: it asks for your name or company and a password. All your modules share it. The signed `.modl` file is in the module's `build/` folder; upload it on the gateway's module page.

- `devkit cert` shows the certificate you have, or creates one without signing anything.
- If you chose a password, `devkit sign` asks for it. In scripts, set `CERT_PASSWORD` instead.
- The certificate is in the devkit's `certs/` folder. Back it up and keep it private: gateways ask to trust a module again when its certificate changes.
- The new certificate is self-signed, which is fine for your own gateways. To use one from a certificate authority, put it in `certs/` as `module-signing.p12` and `module-signing.chain.p7b`, and set `KEY_ALIAS` to its alias in the keystore.

## The test gateways

- There is one for Ignition 8 and one for Ignition 2027. They have separate data, can run at the same time, and are shared by all modules.
- Their data is kept when you deploy or stop them.
- They can only be reached from this computer, because they have a default password and accept unsigned modules.
- Set `GATEWAY_ADMIN_PASSWORD` in `.env` before the first start to change the password.
- To start over with empty gateways, run `make reset` in the devkit folder. **This deletes the projects and settings of both.**

## Use it with Claude Code

This repository includes a skill that teaches [Claude Code](https://claude.com/claude-code) to build modules with the devkit, including the mistakes that are easy to make. Install it once:

```bash
claude plugin marketplace add twillislabs/ignition-module-devkit
claude plugin install ignition-module@ignition-module-devkit
```

Then describe the module you want, or type `/ignition-module:ignition-module`.

## Troubleshooting

| Problem | What to do |
|---|---|
| `devkit: command not found` | Add `~/.local/bin` to your `PATH` |
| `permission denied` for the Docker socket | On Linux, run `sudo usermod -aG docker $USER`, then log out and in |
| `Cannot connect to the Docker daemon` | Start Docker |
| Port 18088, 18089, 18000 or 18001 is in use | Stop the other program, or change the port in `docker-compose.yml` |
| `JAVA_HOME is set to an invalid directory` | The build container is out of date: run `make dev-build` in the devkit folder |
| Gradle fails to load a native library, or its cache is broken | Run `make gradle-reset` in the devkit folder |
| Files in the module belong to another user | Run `make dev-build` in the devkit folder with `UID` and `GID` in `.env` set to the output of `id -u` and `id -g` |
| The gateway page gets status 404 | Look for "Unable to mount routes" in `devkit gateway logs`. One wrong route disables all of them |
| The module does not start | Run `devkit gateway logs` (or `logs 2027`). Check that the hook class in `build.gradle.kts` exists, that `ignitionVersion` is not newer than the gateway, and that a module for a 2027 gateway was built for 2027 |

## Working on the devkit

`make help` lists the maintenance commands. The `make` targets for modules, such as `make module-build`, work on modules inside this repository's `modules/` folder. See [CONTRIBUTING.md](CONTRIBUTING.md) before changing anything.

## License

[Apache 2.0](LICENSE)
