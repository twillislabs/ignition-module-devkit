---
name: ignition-module
description: Create, build, test, sign and debug Ignition modules (.modl files, the Ignition SDK) with the `devkit` command, which needs only Docker and no Java or Gradle. Use this whenever someone wants to write or change an Ignition module, add system.* scripting functions in Java, a Perspective component, a Designer hook or a page in the gateway's web interface, support Ignition 8.3 and 2027, sign a .modl, or find out why a module does not load or a function fails with status code 500, also when they do not mention the devkit. Not for Jython project scripts, Perspective views or tags, which need no module.
---

# Ignition modules with the devkit

The `devkit` command creates a module anywhere, builds it in a container and loads it on a local test gateway. Its [README](https://github.com/twillislabs/ignition-module-devkit) is the user guide. This skill is about doing the work well.

## Before you start

**Is a module needed?** Project scripts, WebDev and Perspective views are quicker to write and maintain. A module is worth it for Java libraries, new `system.*` functions, new Perspective components, gateway pages, or code to install on many gateways. If a script would do, say so first.

**Is the devkit there?** Check `command -v devkit`. If it is missing, ask before you install it:

```bash
git clone https://github.com/twillislabs/ignition-module-devkit
cd ignition-module-devkit && make install
```

**Ask for the names before you create anything**, unless the user already gave them. They end up in the code, on every gateway and in people's scripts, so they are hard to change later. Ask in one go, with a suggestion for each:

| Ask for | Example | Used for |
|---|---|---|
| Prefix | `com.acme` | The start of the module ID and the Java package. Usually the reversed web domain of the company or person who publishes the module |
| Display name | `Label Printing` | The module list, and without spaces the menu, the class names and the scripting functions |

Only the user knows the prefix. Do not take it from the devkit's or this skill's address, a Git account, an email address, a folder name or another module: those often belong to someone else, or to a different project. You may offer such a name as a suggestion, but wait for the answer.

Then show what follows from the answers and let the user correct it, for example: module ID `com.acme.labelprinting`, scripting functions `system.labelprinting`, folder `label-printing`. If nobody can answer, use `com.example`, and say that it has to be replaced before the module is given to anyone.

**Also settle the oldest Ignition version to support.** A module does not load on an older gateway than it was built for. Ignition 2027 refuses modules built for 8.x and needs its own build.

## Create

Run `devkit new` in the folder where the project should go, not inside the devkit:

```bash
devkit new label-printing --id com.acme.labelprinting --name "Label Printing" --ignition 8.3.0 --with scripting,gateway-page
```

| Part | Adds | Ignition |
|---|---|---|
| `designer` | A Designer hook | 8.1+ |
| `perspective` | A component, drawn in TypeScript | 8.1+ |
| `scripting` | A function in `system.<name>` for the gateway, Perspective and the Designer | 8.3+ |
| `gateway-page` | A page in the gateway's web interface, with a route it calls | 8.3+ |

Choose the parts now. There is no command that adds one to an existing module; create a throwaway module with that part and copy the files over. Each part is a small working example: change it into the real thing instead of starting from nothing. Also replace `moduleDescription` in `gradle.properties`, and the page and menu names, which are made from the module name without spaces.

## Where code goes

| Folder | Runs in | Put here |
|---|---|---|
| `common/` | Gateway and Designer | Script functions, shared types, component descriptors |
| `gateway/` | Gateway | The real work: network, files, databases, routes |
| `designer/` | Designer | Only what the Designer needs |
| `web/` | Browser | TypeScript for components and pages |

Keep the work on the gateway and let the Designer call it. A Designer often runs on a laptop that cannot reach the same servers.

Prefer the JDK to extra libraries: each one is shipped inside the module and has to be kept up to date.

## Work loop

1. Write the code, with JUnit tests for the logic that needs no gateway. New modules have no test setup; [references/testing.md](references/testing.md) has it, and a test that calls a function like the Designer does.
2. Run `devkit deploy`. It builds, runs the tests, restarts the test gateway and waits until the module has started.
3. **Check that the feature works, not only that the module started.** Modules start even if their routes, page or Designer calls are broken. See below.
4. Raise `moduleVersion` in `gradle.properties` before you give someone a new build, so that they can tell the two apart.

Read [references/pitfalls.md](references/pitfalls.md) before you write scripting functions, routes or a page, and whenever something fails. It covers mistakes that compile, load and pass simple tests.

`devkit help` lists all commands. `devkit gradle <task>` runs any Gradle task and `devkit gateway logs` follows the log.

## Checking a module

| Part | How |
|---|---|
| Any | Search the gateway log for warnings that name the module, above all "Unable to mount routes" |
| Gateway page | Log in with a browser and use it. Without a login, its routes must answer 401 to their own method, such as `POST` |
| Perspective | Open a view that contains the component, also with changed properties |
| Scripting, gateway | Call the function from a script. [references/testing.md](references/testing.md) shows how without a Designer |
| Scripting, Designer | Write the call test in [references/testing.md](references/testing.md), and ask the user to run it in the Script Console after reopening the Designer |

You usually cannot open a Designer. Say plainly that this part is untested, and give the user the exact line to run and the result to expect. A function that works on the gateway can still fail in the Designer, because only that call goes over the network.

The test gateways are at http://localhost:18088 (Ignition 8) and http://localhost:18089 (2027), with the user `admin` and the password `password`.

## Sign and hand over

`devkit sign` writes `build/<Name>.modl`, which other gateways accept once someone trusts its certificate.

The first signing creates a certificate that all later modules share. It asks for a name and a password, but only in a terminal; without one it silently uses a generic name and a default password. So when `devkit cert` has not been run yet, ask the user to run it, or to agree to the defaults.

Tell the user the file's full path, the oldest gateway version it runs on, that they must reopen the Designer, and what you could not test.

## Ask first

- `make reset` in the devkit deletes the projects and settings of the test gateways.
- Replacing the certificate in `certs/` makes gateways ask to trust every module again.
- Anything that reaches a real system: printing, writing to a PLC, sending messages. Test against a stand-in, such as a container on the network `ignition-module-devkit_default`.

## Looking up the SDK

The API differs between versions, so check instead of guessing:

- [Example modules](https://github.com/inductiveautomation/ignition-sdk-examples), with a branch per version, such as `ignition-8.3` and `ignition-2027`.
- [The SDK guide](https://www.sdk-docs.inductiveautomation.com/).
- The classes themselves, when both are silent. [references/testing.md](references/testing.md#looking-into-the-sdk) shows how to read them with `javap`.
