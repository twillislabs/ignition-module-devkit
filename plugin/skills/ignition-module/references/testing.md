# Testing a module

- [Unit tests](#unit-tests)
- [A call from the Designer](#a-call-from-the-designer)
- [Functions on the gateway, without a Designer](#functions-on-the-gateway-without-a-designer)
- [Routes and pages](#routes-and-pages)
- [Looking into the SDK](#looking-into-the-sdk)

## Unit tests

New modules have no test setup. Add this to the `build.gradle.kts` of each folder with tests. The SDK is `compileOnly`, so the tests need it separately.

```kotlin
dependencies {
    // In common/, use ignition-common instead of gateway-api.
    testImplementation("com.inductiveautomation.ignitionsdk:gateway-api:$ignitionVersion")
    testImplementation("org.junit.jupiter:junit-jupiter:5.13.4")
    testRuntimeOnly("org.junit.platform:junit-platform-launcher:1.13.4")
}

tasks.test {
    useJUnitPlatform()
}
```

Tests go into `src/test/java`. `devkit deploy` and `devkit build` run them; `devkit gradle test` runs only them.

To call script functions from Python in a test, use `PythonInterpreter` and add `systemProperty("python.import.site", "false")` to `tasks.test`, because the SDK's Jython has no standard library. Add `.jython_cache/` to `.gitignore`.

## A call from the Designer

This test, for the generated `greet` function of a module `com.example.mymodule`, takes the same way as a call from the Designer: encoded, decoded without the module's class loader, found through the router and called by reflection. Write one for every function that sends or returns your own types. Put it in `gateway/src/test/java/com/example/mymodule/gateway/DesignerCallTest.java`.

```java
package com.example.mymodule.gateway;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.example.mymodule.common.MyModuleModuleInfo;
import com.example.mymodule.common.MyModuleRpc;
import com.inductiveautomation.ignition.common.rpc.RpcCall;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.util.List;
import java.util.concurrent.Callable;
import org.junit.jupiter.api.Test;

class DesignerCallTest {
    @Test
    void greets() throws Throwable {
        assertEquals("Hello, Ann! This is the gateway.", call("greet", "Ann"));
    }

    private static Object call(String function, Object... arguments) throws Throwable {
        // The second value is the packageId of the RPC interface.
        RpcCall call = new RpcCall(MyModuleModuleInfo.MODULE_ID, "mymodule", function);
        var request = new ByteArrayOutputStream();
        MyModuleRpc.SERIALIZER.writeParameters(request, call, arguments);
        List<Object> received = withoutModuleClasses(() -> MyModuleRpc.SERIALIZER.readParameters(
            new ByteArrayInputStream(request.toByteArray()), call));

        Object result = new MyModuleGatewayHook().getRpcImplementation().orElseThrow()
            .getRpcRouter().getRpcHandler(call).orElseThrow().handle(null, received);

        var response = new ByteArrayOutputStream();
        MyModuleRpc.SERIALIZER.writeReturnValue(response, call, result);
        return withoutModuleClasses(() -> MyModuleRpc.SERIALIZER.readReturnValue(
            new ByteArrayInputStream(response.toByteArray()), call));
    }

    private static <T> T withoutModuleClasses(Callable<T> action) throws Exception {
        Thread thread = Thread.currentThread();
        ClassLoader previous = thread.getContextClassLoader();
        thread.setContextClassLoader(ClassLoader.getPlatformClassLoader());
        try {
            return action.call();
        } finally {
            thread.setContextClassLoader(previous);
        }
    }
}
```

## Functions on the gateway, without a Designer

A Perspective view can run a script, and a project is only a folder of files. Create one on the **test** gateway with these files, copy it to `/usr/local/bin/ignition/data/projects/` in the gateway container, and restart the container so that the gateway reads it. Then open `http://localhost:18088/data/perspective/client/<project>` in a browser, which runs the script.

| File in the project | Content |
|---|---|
| `project.json` | `{"title":"check","description":"","parent":"","enabled":true,"inheritable":false}` |
| `ignition/script-python/check/code.py` | `def run():` with your calls. Write results to `system.util.getLogger("check").info(...)`, also those of failing calls |
| `com.inductiveautomation.perspective/page-config/config.json` | `{"pages":{"/":{"title":"Check","viewPath":"Main"}},"sharedDocks":{"cornerPriority":"top-bottom"}}` |
| `com.inductiveautomation.perspective/views/Main/view.json` | A label with an expression binding `runScript("check.run", 0)`, or the component to check |
| `resource.json` next to each of the last three | `{"scope":"A","version":1,"restricted":false,"overridable":true,"files":["code.py"],"attributes":{}}`, with the scope `G` and the file's own name for the Perspective ones |

Delete the project when you are done.

## Routes and pages

Without a login, call each route with **its own method**:

```bash
curl -s -o /dev/null -w '%{http_code}\n' -X POST http://localhost:18088/data/<module id>/<route>
```

401 is right: the route exists and is protected. 404 means the wrong method or path, or that no route was mounted; look for "Unable to mount routes" in the log. After logging in, 403 means that the CSRF token is missing.

To check the page itself, use a browser. If you have no browser tool, a headless one such as Playwright can log in at `/app/home` and open the page. If that is not possible either, say that nobody has looked at the page.

## Looking into the SDK

`devkit shell` also runs commands from standard input:

```bash
devkit shell <<'EOF'
cp=$(find ~/.gradle/caches -name '*.jar' -path '*inductiveautomation*' | tr '\n' ':')
javap -cp "$cp" com.inductiveautomation.ignition.common.rpc.RpcCall
EOF
```

Search all the jars, as above. The classes are not in the jar that the dependency is named after: `ignitionsdk:ignition-common` only refers to others.
