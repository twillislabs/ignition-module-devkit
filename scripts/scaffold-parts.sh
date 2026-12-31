# shellcheck shell=bash disable=SC2154
# Optional parts of a new module. scaffold-module.sh sources this file and sets
# the variables used here.

# A Designer hook. With Perspective, it also registers the component.
write_designer() {
  local java_dir="$module_dir/designer/src/main/java/$package_path/designer"
  local imports="" startup="" shutdown="" perspective_deps=""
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

import com.inductiveautomation.ignition.common.licensing.LicenseState;
import com.inductiveautomation.ignition.designer.model.AbstractDesignerModuleHook;
import com.inductiveautomation.ignition.designer.model.DesignerContext;
${imports}import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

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
    }
}
EOF2
}

# One Perspective component: Java in common/ and gateway/, TypeScript in web/.
write_perspective() {
  local common_dir="$module_dir/common/src/main"
  local web_version
  # The web packages are numbered 2.1.x for Ignition 8.1 and 2.3.x for 8.3.
  case "$ignition_version" in
    8.*) web_version="2.${ignition_version#8.}" ;;
    *) web_version="$ignition_version" ;;
  esac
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

  cat > "$module_dir/gateway/build.gradle.kts" <<EOF2
import com.github.gradle.node.npm.task.NpmTask

plugins {
    id("com.github.node-gradle.node") version "7.1.0"
}

val ignitionVersion: String by rootProject

dependencies {
    implementation(project(":common"))
    compileOnly("com.inductiveautomation.ignitionsdk:gateway-api:\$ignitionVersion")
    compileOnly("com.inductiveautomation.ignitionsdk:perspective-common:\$ignitionVersion")
    compileOnly("com.inductiveautomation.ignitionsdk:perspective-gateway:\$ignitionVersion")
}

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
    inputs.files(rootProject.fileTree("web") { include("package*.json", "tsconfig.json", "build.mjs") })
    outputs.dir(rootProject.file("web/dist"))
}

// The gateway serves the files in mounted/ at /res/<module id>/.
tasks.processResources {
    from(buildWeb) {
        into("mounted")
    }
}
EOF2

  cat > "$module_dir/gateway/src/main/java/$package_path/gateway/${class_prefix}GatewayHook.java" <<EOF2
package ${module_package}.gateway;

import com.inductiveautomation.ignition.common.licensing.LicenseState;
import com.inductiveautomation.ignition.gateway.model.AbstractGatewayModuleHook;
import com.inductiveautomation.ignition.gateway.model.GatewayContext;
import com.inductiveautomation.perspective.common.api.ComponentRegistry;
import com.inductiveautomation.perspective.gateway.api.PerspectiveContext;
import ${module_package}.common.HelloComponent;
import java.util.Optional;

public class ${class_prefix}GatewayHook extends AbstractGatewayModuleHook {
    private GatewayContext context;
    private ComponentRegistry components;

    @Override
    public void setup(GatewayContext context) {
        this.context = context;
    }

    @Override
    public void startup(LicenseState activationState) {
        components = PerspectiveContext.get(context).getComponentRegistry();
        components.registerComponent(HelloComponent.DESCRIPTOR);
    }

    @Override
    public void shutdown() {
        if (components != null) {
            components.removeComponent(HelloComponent.ID);
        }
    }

    /** The folder in this jar that the gateway serves at /res/&lt;module id&gt;/. */
    @Override
    public Optional<String> getMountedResourceFolder() {
        return Optional.of("mounted");
    }
}
EOF2

  cat >> "$module_dir/.gitignore" <<'EOF2'
node_modules/
web/dist/
EOF2

  cat > "$module_dir/web/.npmrc" <<'EOF2'
@inductiveautomation:registry=https://nexus.inductiveautomation.com/repository/node-packages/
EOF2

  cat > "$module_dir/web/package.json" <<EOF2
{
  "name": "${module_slug}-web",
  "private": true,
  "type": "module",
  "scripts": {
    "build": "tsc && node build.mjs"
  },
  "devDependencies": {
    "@inductiveautomation/perspective-client": "${web_version}",
    "@types/react": "^18.3.0",
    "esbuild": "^0.28.2",
    "typescript": "~5.9.3"
  }
}
EOF2

  cat > "$module_dir/web/tsconfig.json" <<'EOF2'
{
  "compilerOptions": {
    "target": "es2020",
    "lib": ["es2020", "dom"],
    "module": "esnext",
    "moduleResolution": "bundler",
    "jsx": "react",
    "strict": true,
    // Perspective types a component's props loosely, so ours do not fit exactly.
    "strictFunctionTypes": false,
    "noEmit": true,
    "skipLibCheck": true,
    "types": []
  },
  "include": ["src"]
}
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
