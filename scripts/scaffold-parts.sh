# shellcheck shell=bash disable=SC2154
# Optional parts of a new module. scaffold-module.sh sources this file and sets
# the variables used here.

# A Designer hook. It also registers the Perspective component and the scripting
# functions, if the module has them.
write_designer() {
  local java_dir="$module_dir/designer/src/main/java/$package_path/designer"
  local imports="" startup="" shutdown="" methods="" perspective_deps=""
  if $with_perspective; then
    imports="import com.inductiveautomation.perspective.designer.api.PerspectiveDesignerInterface;
import ${module_package}.common.HelloComponent;
"
    startup="
        // Puts the component on the Perspective palette.
        PerspectiveDesignerInterface.get(context)
            .getDesignerComponentRegistry()
            .registerComponent(HelloComponent.DESCRIPTOR);"
    shutdown="        PerspectiveDesignerInterface.get(context)
            .getDesignerComponentRegistry()
            .removeComponent(HelloComponent.ID);"
    perspective_deps="
    compileOnly(\"com.inductiveautomation.ignitionsdk:perspective-common:\$ignitionVersion\")
    compileOnly(\"com.inductiveautomation.ignitionsdk:perspective-designer:\$ignitionVersion\")"
  else
    shutdown="        // Undo what startup did."
  fi
  if $with_scripting; then
    imports="import com.inductiveautomation.ignition.client.gateway_interface.GatewayConnection;
import com.inductiveautomation.ignition.common.script.ScriptManager;
${imports}import ${module_package}.common.${class_prefix}ModuleInfo;
import ${module_package}.common.${class_prefix}Rpc;
import ${module_package}.common.${class_prefix}Scripting;
"
    methods="

    /** For the Script Console. The functions run on the gateway. */
    @Override
    public void initializeScriptManager(ScriptManager manager) {
        super.initializeScriptManager(manager);
        ${class_prefix}Scripting.addTo(manager, GatewayConnection.getRpcInterface(
            ${class_prefix}Rpc.SERIALIZER, ${class_prefix}ModuleInfo.MODULE_ID, ${class_prefix}Rpc.class));
    }"
  fi
  imports="import com.inductiveautomation.ignition.common.licensing.LicenseState;
import com.inductiveautomation.ignition.designer.model.AbstractDesignerModuleHook;
import com.inductiveautomation.ignition.designer.model.DesignerContext;
${imports}import org.slf4j.Logger;
import org.slf4j.LoggerFactory;"
  mkdir -p "$java_dir"

  cat > "$module_dir/designer/build.gradle.kts" <<EOF2
val ignitionVersion: String by rootProject

dependencies {
    implementation(project(":common"))
    compileOnly("com.inductiveautomation.ignitionsdk:ignition-common:\$ignitionVersion")
    compileOnly("com.inductiveautomation.ignitionsdk:designer-api:\$ignitionVersion")${perspective_deps}
}
EOF2

  cat > "$java_dir/${class_prefix}DesignerHook.java" <<EOF2
package ${module_package}.designer;

$(LC_ALL=C sort -u <<< "${imports}")

public class ${class_prefix}DesignerHook extends AbstractDesignerModuleHook {
    private static final Logger log = LoggerFactory.getLogger(${class_prefix}DesignerHook.class);

    private DesignerContext context;

    @Override
    public void startup(DesignerContext context, LicenseState activationState) throws Exception {
        super.startup(context, activationState);
        this.context = context;
        log.info("${class_prefix} started in the Designer.");${startup}
    }

    @Override
    public void shutdown() {
${shutdown}
        super.shutdown();
    }${methods}
}
EOF2
}

# One Perspective component: Java in common/, TypeScript in web/. The hooks
# register it.
write_perspective() {
  local common_dir="$module_dir/common/src/main"
  mkdir -p "$common_dir/resources" "$module_dir/web/src"

  cat > "$module_dir/common/build.gradle.kts" <<EOF2
val ignitionVersion: String by rootProject

dependencies {
    compileOnly("com.inductiveautomation.ignitionsdk:ignition-common:\$ignitionVersion")
    compileOnly("com.inductiveautomation.ignitionsdk:perspective-common:\$ignitionVersion")
}
EOF2

  cat > "$common_dir/java/$package_path/common/HelloComponent.java" <<EOF2
package ${module_package}.common;

import com.inductiveautomation.ignition.common.jsonschema.JsonSchema;
import com.inductiveautomation.perspective.common.api.BrowserResource;
import com.inductiveautomation.perspective.common.api.ComponentDescriptor;
import com.inductiveautomation.perspective.common.api.ComponentDescriptorImpl;
import java.util.Set;

/** Describes the component to the gateway and the Designer. It is drawn by web/src/Hello.tsx. */
public final class HelloComponent {
    /** Must match COMPONENT_TYPE in web/src/Hello.tsx. */
    public static final String ID = "${module_id}.hello";

    private static final Set<BrowserResource> RESOURCES = Set.of(
        new BrowserResource(
            "${module_id}-js",
            "/res/" + ${class_prefix}ModuleInfo.MODULE_ID + "/components.js",
            BrowserResource.ResourceType.JS
        )
    );

    public static final ComponentDescriptor DESCRIPTOR = ComponentDescriptorImpl.ComponentBuilder.newBuilder()
        .setId(ID)
        .setModuleId(${class_prefix}ModuleInfo.MODULE_ID)
        .setName("Hello")
        .setPaletteCategory("${class_prefix}")
        .addPaletteEntry("", "Hello", "Shows a text.", null, null)
        .setDefaultMetaName("Hello")
        .setSchema(JsonSchema.parse(HelloComponent.class.getResourceAsStream("/hello.props.json")))
        .setResources(RESOURCES)
        .build();

    private HelloComponent() {
        // Utility class
    }
}
EOF2

  cat > "$common_dir/resources/hello.props.json" <<'EOF2'
{
  "type": "object",
  "properties": {
    "text": {
      "type": "string",
      "description": "The text to show.",
      "default": "Hello, Ignition!"
    },
    "style": {
      "$ref": "urn:ignition-schema:schemas/style-properties.schema.json",
      "default": {
        "classes": ""
      }
    }
  }
}
EOF2

  cat > "$module_dir/web/.npmrc" <<'EOF2'
@inductiveautomation:registry=https://nexus.inductiveautomation.com/repository/node-packages/
EOF2

  cat > "$module_dir/web/build.mjs" <<'EOF2'
import { build } from "esbuild";

// Perspective already loads these in the browser. Use its copies instead of
// bundling our own.
const provided = {
  "react": "React",
  "react-dom": "ReactDOM",
  "mobx": "mobx",
  "mobx-react": "mobxReact",
  "@inductiveautomation/perspective-client": "PerspectiveClient",
};

const useProvided = {
  name: "use-provided",
  setup(build) {
    build.onResolve({ filter: /.*/ }, ({ path }) =>
      path in provided ? { path, namespace: "provided" } : undefined);
    build.onLoad({ filter: /.*/, namespace: "provided" }, ({ path }) =>
      ({ contents: `module.exports = window.${provided[path]};` }));
  },
};

await build({
  entryPoints: { components: "src/index.ts" },
  outdir: "dist",
  bundle: true,
  minify: true,
  sourcemap: true,
  target: "es2020",
  plugins: [useProvided],
});
EOF2

  cat > "$module_dir/web/src/index.ts" <<'EOF2'
import { ComponentRegistry } from "@inductiveautomation/perspective-client";
import { HelloMeta } from "./Hello";

// Register every component here, and in the Java gateway and Designer hooks.
ComponentRegistry.register(new HelloMeta());
EOF2

  # Only the component type needs the module ID, so keep the rest literal.
  sed "s/@MODULE_ID@/$module_id/" > "$module_dir/web/src/Hello.tsx" <<'EOF2'
import * as React from "react";
import {
  Component,
  type ComponentMeta,
  type ComponentProps,
  type PComponent,
  type PropertyTree,
} from "@inductiveautomation/perspective-client";

/** Must match HelloComponent.ID in Java. */
const COMPONENT_TYPE = "@MODULE_ID@.hello";

/** The properties from common/src/main/resources/hello.props.json. */
interface HelloProps {
  text: string;
}

class Hello extends Component<ComponentProps<HelloProps>, {}> {
  render() {
    const { props, emit } = this.props;
    // emit() applies the layout, styles and events set in the Designer.
    return <div {...emit()}>{props.text}</div>;
  }
}

export class HelloMeta implements ComponentMeta {
  getComponentType(): string {
    return COMPONENT_TYPE;
  }

  getViewComponent(): PComponent {
    return Hello;
  }

  getDefaultSize() {
    return { width: 200, height: 40 };
  }

  getPropsReducer(tree: PropertyTree): HelloProps {
    return { text: tree.readString("text", "") };
  }
}
EOF2
}

# Scripting functions, defined in common/ and run on the gateway.
write_scripting() {
  local java_dir="$module_dir/common/src/main/java/$package_path/common"
  local docs_dir="$module_dir/common/src/main/resources/$package_path/common"
  mkdir -p "$docs_dir"

  cat > "$java_dir/${class_prefix}Rpc.java" <<EOF2
package ${module_package}.common;

import com.inductiveautomation.ignition.common.rpc.RpcInterface;
import com.inductiveautomation.ignition.common.rpc.RpcSerializer;
import com.inductiveautomation.ignition.common.rpc.proto.ProtoRpcSerializer;

/**
 * What the gateway does for the scripting functions. The gateway calls it directly, the Designer
 * over the network.
 *
 * <p>Strings, numbers and booleans work as they are. Register your own types with
 * addGsonAdapter below, or calls that send them fail with "Unexpected status code: 500".
 */
@RpcInterface(packageId = "${script_name}")
public interface ${class_prefix}Rpc {
    RpcSerializer SERIALIZER = ProtoRpcSerializer.newBuilder().build();

    String greet(String name);
}
EOF2

  cat > "$java_dir/${class_prefix}ScriptModule.java" <<EOF2
package ${module_package}.common;

import com.inductiveautomation.ignition.common.BundleUtil;
import com.inductiveautomation.ignition.common.script.hints.JythonElement;
import com.inductiveautomation.ignition.common.script.hints.ScriptArg;

/**
 * The system.${script_name} functions. Everything public in this class is visible to scripts.
 *
 * <p>Describe the functions in ${class_prefix}ScriptModule.properties. To raise an error that a
 * script can catch with "except Exception", throw a Python one, such as Py.ValueError(message).
 */
public class ${class_prefix}ScriptModule {
    private static final String DOCS = "${class_prefix}ScriptModule";

    static {
        BundleUtil.get().addBundle(DOCS, ${class_prefix}ScriptModule.class.getClassLoader(),
            ${class_prefix}ScriptModule.class.getName().replace('.', '/'));
    }

    private final ${class_prefix}Rpc gateway;

    ${class_prefix}ScriptModule(${class_prefix}Rpc gateway) {
        this.gateway = gateway;
    }

    @JythonElement(docBundlePrefix = DOCS)
    public String greet(@ScriptArg("name") String name) {
        return gateway.greet(name);
    }
}
EOF2

  cat > "$docs_dir/${class_prefix}ScriptModule.properties" <<'EOF2'
greet.desc=Returns a greeting from the gateway.
greet.param.name=Who to greet.
greet.returns=The greeting.
EOF2

  cat > "$java_dir/${class_prefix}Scripting.java" <<EOF2
package ${module_package}.common;

import com.inductiveautomation.ignition.common.script.ScriptManager;
import com.inductiveautomation.ignition.common.script.hints.PropertiesFileDocProvider;

/** Adds system.${script_name} to a script manager. */
public final class ${class_prefix}Scripting {
    private ${class_prefix}Scripting() {
        // Utility class
    }

    public static void addTo(ScriptManager manager, ${class_prefix}Rpc gateway) {
        manager.addScriptModule(
            "system.${script_name}", new ${class_prefix}ScriptModule(gateway), new PropertiesFileDocProvider());
    }
}
EOF2

  cat > "$module_dir/gateway/src/main/java/$package_path/gateway/${class_prefix}RpcImpl.java" <<EOF2
package ${module_package}.gateway;

import ${module_package}.common.${class_prefix}Rpc;

/** Has to be public, because the gateway calls it by reflection for the Designer. */
public final class ${class_prefix}RpcImpl implements ${class_prefix}Rpc {
    @Override
    public String greet(String name) {
        return "Hello, " + name + "! This is the gateway.";
    }
}
EOF2
}

# A page in the gateway's web interface, and a route that it calls.
write_page() {
  mkdir -p "$module_dir/web/src/page"

  cat > "$module_dir/gateway/src/main/java/$package_path/gateway/${class_prefix}Routes.java" <<EOF2
package ${module_package}.gateway;

import com.inductiveautomation.ignition.common.gson.Gson;
import com.inductiveautomation.ignition.common.gson.JsonParseException;
import com.inductiveautomation.ignition.gateway.dataroutes.HttpMethod;
import com.inductiveautomation.ignition.gateway.dataroutes.PermissionType;
import com.inductiveautomation.ignition.gateway.dataroutes.RouteGroup;
import jakarta.servlet.http.HttpServletResponse;
import java.util.Map;

/** What the page calls, at /data/&lt;module id&gt;/. */
final class ${class_prefix}Routes {
    private static final Gson GSON = new Gson();

    private record GreetRequest(String name) {
    }

    private ${class_prefix}Routes() {
        // Utility class
    }

    static void mount(RouteGroup routes) {
        routes.newRoute("/greet")
            .method(HttpMethod.POST)
            .type(RouteGroup.TYPE_JSON)
            // POST needs WRITE. With READ, the gateway only accepts GET, and mounts no route at all.
            .requirePermission(PermissionType.WRITE)
            .nocache()
            .handler((request, response) -> greet(request.readBody(), response))
            .mount();
    }

    private static String greet(String body, HttpServletResponse response) {
        GreetRequest request;
        try {
            request = GSON.fromJson(body, GreetRequest.class);
        } catch (JsonParseException e) {
            request = null;
        }
        if (request == null || request.name() == null || request.name().isBlank()) {
            response.setStatus(HttpServletResponse.SC_BAD_REQUEST);
            return GSON.toJson(Map.of("error", "Enter a name"));
        }
        return GSON.toJson(Map.of("message", "Hello, " + request.name() + "! This is the gateway."));
    }
}
EOF2

  cat > "$module_dir/web/build-page.mjs" <<'EOF2'
import { build } from "esbuild";
import { mkdir, writeFile } from "node:fs/promises";

// The gateway's web interface already loads these. Use its copies instead of
// bundling our own.
const provided = ["react", "react-redux", "@inductiveautomation/ignition-web-ui"];

const { outputFiles } = await build({
  entryPoints: ["src/page/index.ts"],
  bundle: true,
  minify: true,
  format: "cjs",
  target: "es2020",
  external: provided,
  write: false,
});

// The gateway loads pages with SystemJS, a format esbuild cannot write itself.
const names = JSON.stringify(provided);
await mkdir("dist", { recursive: true });
await writeFile("dist/page.js", `System.register(${names}, function (_export) {
  var provided = {};
  return {
    setters: ${names}.map(function (name) {
      return function (m) { provided[name] = m.__useDefault ? m.default : m; };
    }),
    execute: function () {
      var module = { exports: {} };
      (function (module, exports, require) {
${outputFiles[0].text}
      })(module, module.exports, function (name) { return provided[name]; });
      _export(module.exports);
    }
  };
});
`);
EOF2

  cat > "$module_dir/web/src/page/index.ts" <<'EOF2'
// The gateway hook mounts a page by the name it is exported with here.
export { HelloPage } from "./HelloPage";
EOF2

  cat > "$module_dir/web/src/page/provided.d.ts" <<'EOF2'
declare module "react-redux" {
  export function useSelector<T>(selector: (state: any) => T): T;
}

// Only what the page uses. The real package has many more components, and many
// dependencies. Declare others here before you use them.
declare module "@inductiveautomation/ignition-web-ui" {
  import type { ComponentType, ReactNode } from "react";

  export const PageHeader: ComponentType<{ pageTitle: string }>;
  export const Button: ComponentType<{
    children: ReactNode;
    colorClass?: "primary" | "secondary" | "tertiary" | "destructive" | "link";
    disabled?: boolean;
    onClick?: () => void;
    type?: "button" | "submit";
  }>;
}
EOF2

  sed "s/@MODULE_ID@/$module_id/" > "$module_dir/web/src/page/api.ts" <<'EOF2'
/** Calls a route of this module. The gateway refuses changes without the token. */
export async function post<T>(route: string, body: object, csrfToken?: string): Promise<T> {
  const response = await fetch(`/data/@MODULE_ID@/${route}`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      ...(csrfToken ? { "X-CSRF-Token": csrfToken } : {}),
    },
    body: JSON.stringify(body),
  });
  const result = await response.json().catch(() => ({}));
  if (!response.ok) {
    throw new Error(result.error ?? `The gateway answered with status ${response.status}.`);
  }
  return result;
}
EOF2

  sed "s/@CLASS_PREFIX@/$class_prefix/" > "$module_dir/web/src/page/HelloPage.tsx" <<'EOF2'
import * as React from "react";
import { useState } from "react";
import { Button, PageHeader } from "@inductiveautomation/ignition-web-ui";
import { useSelector } from "react-redux";
import { post } from "./api";

export function HelloPage() {
  const csrfToken = useSelector((state) => state.userSession?.csrfToken as string | undefined);
  const [name, setName] = useState("");
  const [answer, setAnswer] = useState("");

  const greet = async (event: React.FormEvent) => {
    event.preventDefault();
    try {
      setAnswer((await post<{ message: string }>("greet", { name }, csrfToken)).message);
    } catch (error) {
      setAnswer(error instanceof Error ? error.message : String(error));
    }
  };

  return (
    <div style={{ padding: 16 }}>
      <PageHeader pageTitle="@CLASS_PREFIX@" />
      <form onSubmit={greet} style={{ display: "flex", gap: 12, alignItems: "center", margin: "16px 0" }}>
        <label>
          Your name{" "}
          <input value={name} onChange={(event) => setName(event.target.value)} />
        </label>
        <Button type="submit" colorClass="primary">Greet</Button>
      </form>
      <p role="status">{answer}</p>
    </div>
  );
}
EOF2
}

# The files that the Perspective component and the gateway page share.
write_web() {
  local web_version script="tsc" perspective_client="" function_types=""
  if $with_perspective; then
    # The web packages are numbered 2.1.x for Ignition 8.1 and 2.3.x for 8.3.
    case "$ignition_version" in
      8.*) web_version="2.${ignition_version#8.}" ;;
      *) web_version="$ignition_version" ;;
    esac
    script="$script && node build.mjs"
    perspective_client="
    \"@inductiveautomation/perspective-client\": \"${web_version}\","
    function_types="
    // Perspective types a component's props loosely, so ours do not fit exactly.
    \"strictFunctionTypes\": false,"
  fi
  if $with_page; then
    script="$script && node build-page.mjs"
  fi

  cat >> "$module_dir/.gitignore" <<'EOF2'
node_modules/
web/dist/
EOF2

  cat > "$module_dir/web/package.json" <<EOF2
{
  "name": "${module_slug}-web",
  "private": true,
  "type": "module",
  "scripts": {
    "build": "${script}"
  },
  "devDependencies": {${perspective_client}
    "@types/react": "^18.3.0",
    "esbuild": "^0.28.2",
    "typescript": "~5.9.3"
  }
}
EOF2

  cat > "$module_dir/web/tsconfig.json" <<EOF2
{
  "compilerOptions": {
    "target": "es2020",
    "lib": ["es2020", "dom"],
    "module": "esnext",
    "moduleResolution": "bundler",
    "jsx": "react",
    "strict": true,${function_types}
    "noEmit": true,
    "skipLibCheck": true,
    "types": []
  },
  "include": ["src"]
}
EOF2
}

# The gateway's build file and hook, with what the chosen parts need.
write_gateway() {
  local node_import="" node_plugin="" node_tasks="" deps=""
  local imports="" fields="" setup="" startup="        // No-op" shutdown="" methods="" components_field=""

  if $with_perspective; then
    deps="
    compileOnly(\"com.inductiveautomation.ignitionsdk:perspective-common:\$ignitionVersion\")
    compileOnly(\"com.inductiveautomation.ignitionsdk:perspective-gateway:\$ignitionVersion\")"
    imports="${imports}import com.inductiveautomation.perspective.common.api.ComponentRegistry;
import com.inductiveautomation.perspective.gateway.api.PerspectiveContext;
import ${module_package}.common.HelloComponent;
import java.util.Optional;
"
    components_field="
    private ComponentRegistry components;"
    startup="        components = PerspectiveContext.get(context).getComponentRegistry();
        components.registerComponent(HelloComponent.DESCRIPTOR);"
    shutdown="        if (components != null) {
            components.removeComponent(HelloComponent.ID);
        }"
  else
    shutdown="        // Undo what startup did."
  fi

  if $with_scripting; then
    imports="${imports}import com.inductiveautomation.ignition.common.script.ScriptManager;
import com.inductiveautomation.ignition.gateway.rpc.GatewayRpcImplementation;
import ${module_package}.common.${class_prefix}Rpc;
import ${module_package}.common.${class_prefix}Scripting;
import java.util.Optional;
"
    fields="    private final ${class_prefix}Rpc rpc = new ${class_prefix}RpcImpl();
"
    methods="${methods}

    @Override
    public void initializeScriptManager(ScriptManager manager) {
        super.initializeScriptManager(manager);
        ${class_prefix}Scripting.addTo(manager, rpc);
    }

    /** For scripts in the Designer. Vision clients cannot call it. */
    @Override
    public Optional<GatewayRpcImplementation> getRpcImplementation() {
        return Optional.of(GatewayRpcImplementation.of(${class_prefix}Rpc.SERIALIZER, rpc));
    }"
  fi

  if $with_page; then
    imports="${imports}import com.inductiveautomation.ignition.gateway.dataroutes.PermissionType;
import com.inductiveautomation.ignition.gateway.dataroutes.RouteGroup;
import com.inductiveautomation.ignition.gateway.web.systemjs.SystemJsModule;
import ${module_package}.common.${class_prefix}ModuleInfo;
import java.util.Optional;
"
    setup="

        // Other sections are getPlatform, getConnections, getNetwork, getServices and getDiagnostics.
        String id = ${class_prefix}ModuleInfo.MODULE_ID;
        SystemJsModule script = new SystemJsModule(id, \"/res/\" + id + \"/page.js\");
        context.getWebResourceManager().getNavigationModel().getHome().addCategory(id, category -> category
            .label(\"${class_prefix}\")
            .addPage(\"Hello\", page -> page
                .requiredPermission(PermissionType.WRITE)
                .mount(\"/${module_slug}\", \"HelloPage\", script)));"
    methods="${methods}

    @Override
    public void mountRouteHandlers(RouteGroup routes) {
        ${class_prefix}Routes.mount(routes);
    }"
  fi

  if $with_perspective || $with_page; then
    methods="${methods}

    /** The folder in this jar that the gateway serves at /res/&lt;module id&gt;/. */
    @Override
    public Optional<String> getMountedResourceFolder() {
        return Optional.of(\"mounted\");
    }"
    node_import="import com.github.gradle.node.npm.task.NpmTask

"
    node_plugin="plugins {
    id(\"com.github.node-gradle.node\") version \"7.1.0\"
}

"
    node_tasks='

// Gradle downloads this Node.js version, so it does not have to be installed.
node {
    version.set("22.22.0")
    download.set(true)
    nodeProjectDir.set(rootProject.file("web"))
}

val buildWeb = tasks.register<NpmTask>("buildWeb") {
    description = "Checks and bundles the TypeScript code in web/."
    dependsOn(tasks.npmInstall)
    args.set(listOf("run", "build"))
    inputs.dir(rootProject.file("web/src"))
    inputs.files(rootProject.fileTree("web") { include("package*.json", "tsconfig.json", "build*.mjs") })
    outputs.dir(rootProject.file("web/dist"))
}

// The gateway serves the files in mounted/ at /res/<module id>/.
tasks.processResources {
    from(buildWeb) {
        into("mounted")
    }
}'
  fi

  imports="import com.inductiveautomation.ignition.common.licensing.LicenseState;
import com.inductiveautomation.ignition.gateway.model.AbstractGatewayModuleHook;
import com.inductiveautomation.ignition.gateway.model.GatewayContext;
${imports}"

  cat > "$module_dir/gateway/build.gradle.kts" <<EOF2
${node_import}${node_plugin}val ignitionVersion: String by rootProject

dependencies {
    implementation(project(":common"))
    compileOnly("com.inductiveautomation.ignitionsdk:gateway-api:\$ignitionVersion")${deps}
}${node_tasks}
EOF2

  cat > "$module_dir/gateway/src/main/java/$package_path/gateway/${class_prefix}GatewayHook.java" <<EOF2
package ${module_package}.gateway;

$(LC_ALL=C sort -u <<< "${imports%$'\n'}")

public class ${class_prefix}GatewayHook extends AbstractGatewayModuleHook {
${fields}    private GatewayContext context;${components_field}

    @Override
    public void setup(GatewayContext context) {
        this.context = context;${setup}
    }

    @Override
    public void startup(LicenseState activationState) {
${startup}
    }

    @Override
    public void shutdown() {
${shutdown}
    }${methods}
}
EOF2
}
