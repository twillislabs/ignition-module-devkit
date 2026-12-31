#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 3 || $# -gt 6 ]]; then
  echo "Usage: $0 <module_dir> <module_id> <module_name> [module_package] [ignition_version|latest] [parts]" >&2
  echo "Example: $0 my-module com.acme.mymodule MyModule com.acme.mymodule 8.3.3" >&2
  echo "Example: $0 my-module com.acme.mymodule MyModule com.acme.mymodule latest" >&2
  echo "Example: $0 my-module com.acme.mymodule MyModule com.acme.mymodule 8.3.3 designer,perspective" >&2
  exit 1
fi

module_dir="$1"
module_id="$2"
module_name="$3"
module_package="${4:-$module_id}"
ignition_version="${5:-latest}"
with_designer=false
with_perspective=false
with_scripting=false
with_page=false
IFS=', ' read -r -a parts <<< "${6:-}"
for part in ${parts[@]+"${parts[@]}"}; do
  case "$part" in
    designer) with_designer=true ;;
    # The Designer needs to know about a component to offer it.
    perspective) with_designer=true with_perspective=true ;;
    # The Script Console is in the Designer.
    scripting) with_designer=true with_scripting=true ;;
    gateway-page) with_page=true ;;
    *)
      echo "Error: unknown part '$part'. Use 'designer', 'perspective', 'scripting' or 'gateway-page'." >&2
      exit 1
      ;;
  esac
done
module_project_name="$(basename "$module_dir")"
ignition_sdk_nexus_base="${IGNITION_SDK_NEXUS_BASE:-https://nexus.inductiveautomation.com/repository/public}"
ignition_sdk_group_id="${IGNITION_SDK_GROUP_ID:-com.inductiveautomation.ignitionsdk}"
ignition_sdk_artifact_id="${IGNITION_SDK_ARTIFACT_ID:-ignition-common}"

resolve_latest_ignition_sdk_version() {
  local group_path metadata_url metadata version
  # Newest final release. The metadata's own <release> can be a beta.
  group_path="${ignition_sdk_group_id//./\/}"
  metadata_url="${ignition_sdk_nexus_base%/}/${group_path}/${ignition_sdk_artifact_id}/maven-metadata.xml"
  metadata="$(curl -fsSL "$metadata_url")"

  version="$(printf '%s' "$metadata" | sed -nE 's|.*<version>([0-9]+\.[0-9]+\.[0-9]+)</version>.*|\1|p' | sort -V | tail -n 1)"
  if [[ -z "$version" ]]; then
    echo "Error: could not resolve latest Ignition SDK version from $metadata_url" >&2
    return 1
  fi

  printf '%s' "$version"
}

if [[ -z "$ignition_version" || "$ignition_version" == "latest" ]]; then
  ignition_version="$(resolve_latest_ignition_sdk_version)"
  echo "Resolved latest Ignition SDK version: $ignition_version"
fi

if { $with_scripting || $with_page; } && [[ "$ignition_version" =~ ^([0-9]+)\.([0-9]+) ]] \
  && ((BASH_REMATCH[1] < 8 || (BASH_REMATCH[1] == 8 && BASH_REMATCH[2] < 3))); then
  echo "Error: 'scripting' and 'gateway-page' need Ignition 8.3 or later, not $ignition_version." >&2
  exit 1
fi

if [[ -e "$module_dir" ]]; then
  echo "Error: target directory '$module_dir' already exists." >&2
  exit 1
fi

if [[ ! "$module_package" =~ ^[a-zA-Z_][a-zA-Z0-9_.]*$ ]]; then
  echo "Error: module_package '$module_package' is not a valid Java package." >&2
  exit 1
fi

if [[ ! "$module_id" =~ ^[a-zA-Z0-9_.-]+$ ]]; then
  echo "Error: module_id '$module_id' contains invalid characters." >&2
  exit 1
fi

class_prefix="$(echo "$module_name" | tr -cd '[:alnum:]')"
if [[ -z "$class_prefix" ]]; then
  echo "Error: module_name must contain at least one letter or number." >&2
  exit 1
fi

package_path="${module_package//./\/}"
module_desc="Bare-bones Ignition module scaffold for ${module_name}."
module_slug="$(echo "$module_name" | tr '[:upper:]' '[:lower:]' | tr -cs '[:alnum:]' '-')"
module_slug="${module_slug#-}"
module_slug="${module_slug%-}"
# Scripts call system.<script_name>. Do not replace a part of Ignition itself.
script_name="$(tr '[:upper:]' '[:lower:]' <<< "$class_prefix")"
case "$script_name" in
  alarm | bacnet | config | dataset | date | db | device | dnp | dnp3 | eam | event | file | groups | gui | historian | \
    iec61850 | kafka | math | mongodb | nav | net | opc | opchda | opcua | perspective | print | report | roster | \
    secrets | secsgem | security | serial | sfc | tag | twilio | user | util | vision)
    script_name="${script_name}module"
    ;;
esac
module_url="https://example.com/${module_slug}"

settings_lines=""
hook_lines=""
scope_lines=""
common_scope=GC
dependency_lines=""
if $with_designer; then
  settings_lines=$'\ninclude(":designer")'
  hook_lines=",
            \"${module_package}.designer.${class_prefix}DesignerHook\" to \"D\""
  scope_lines=$'\n            ":designer" to "D",'
  common_scope=GCD
fi
if $with_perspective; then
  dependency_lines='
    moduleDependencies.put("com.inductiveautomation.perspective", "GD")
'
fi

mkdir -p "$module_dir/common/src/main/java/$package_path/common"
mkdir -p "$module_dir/gateway/src/main/java/$package_path/gateway"

cat > "$module_dir/LICENSE.txt" <<EOF2
Apache-2.0
EOF2

cat > "$module_dir/.gitignore" <<EOF2
.gradle/
build/
.idea/
.vscode/
*.p12
*.pem
EOF2

cat > "$module_dir/settings.gradle.kts" <<EOF2
pluginManagement {
    repositories {
        gradlePluginPortal()
        maven {
            url = uri("https://nexus.inductiveautomation.com/repository/public/")
        }
    }
}

rootProject.name = "${module_project_name}"

include(":common")
include(":gateway")${settings_lines}
EOF2

cat > "$module_dir/gradle.properties" <<EOF2
ignitionVersion=${ignition_version}
moduleId=${module_id}
moduleName=${module_name}
moduleVersion=0.1.0
moduleDescription=${module_desc}
moduleProjectUrl=${module_url}
moduleLicense=LICENSE.txt
moduleFree=true
EOF2

cat > "$module_dir/build.gradle.kts" <<EOF2
import org.gradle.api.plugins.JavaPluginExtension
import org.gradle.jvm.toolchain.JavaLanguageVersion

plugins {
    id("io.ia.sdk.modl") version "0.5.0"
}

group = "${module_package}"

val ignitionVersion: String by project

// Ignition 2027 runs on Java 25, Ignition 8 on Java 17.
val javaVersion = if (ignitionVersion.substringBefore(".").toInt() >= 2027) 25 else 17

val moduleIdProp = providers.gradleProperty("moduleId")
val moduleNameProp = providers.gradleProperty("moduleName")
val moduleVersionProp = providers.gradleProperty("moduleVersion")
val moduleDescriptionProp = providers.gradleProperty("moduleDescription")
val moduleProjectUrlProp = providers.gradleProperty("moduleProjectUrl")
val moduleLicenseProp = providers.gradleProperty("moduleLicense")
val moduleFreeProp = providers.gradleProperty("moduleFree").map { it.toBoolean() }.orElse(true)

allprojects {
    repositories {
        mavenCentral()
        maven {
            url = uri("https://nexus.inductiveautomation.com/repository/public/")
        }
    }
}

subprojects {
    plugins.apply("java-library")
    extensions.configure<JavaPluginExtension> {
        toolchain {
            languageVersion.set(JavaLanguageVersion.of(javaVersion))
        }
    }
}

ignitionModule {
    name.set(moduleNameProp)
    id.set(moduleIdProp)
    moduleVersion.set(moduleVersionProp)
    this.moduleDescription.set(moduleDescriptionProp)
    requiredIgnitionVersion.set(ignitionVersion)
    freeModule.set(moduleFreeProp)
    license.set(moduleLicenseProp)
    skipModlSigning.set(true)
    metaInfo.put("projectUrl", moduleProjectUrlProp)
${dependency_lines}
    hooks.putAll(
        mapOf(
            "${module_package}.gateway.${class_prefix}GatewayHook" to "G"${hook_lines}
        )
    )

    projectScopes.putAll(
        mapOf(
            ":gateway" to "G",${scope_lines}
            ":common" to "${common_scope}"
        )
    )
}
EOF2

cat > "$module_dir/common/build.gradle.kts" <<EOF2
val ignitionVersion: String by rootProject

dependencies {
    compileOnly("com.inductiveautomation.ignitionsdk:ignition-common:\$ignitionVersion")
}
EOF2

cat > "$module_dir/gateway/build.gradle.kts" <<EOF2
val ignitionVersion: String by rootProject

dependencies {
    implementation(project(":common"))
    compileOnly("com.inductiveautomation.ignitionsdk:gateway-api:\$ignitionVersion")
}
EOF2

cat > "$module_dir/common/src/main/java/$package_path/common/${class_prefix}ModuleInfo.java" <<EOF2
package ${module_package}.common;

public final class ${class_prefix}ModuleInfo {
    public static final String MODULE_ID = "${module_id}";

    private ${class_prefix}ModuleInfo() {
        // Utility class
    }
}
EOF2

cat > "$module_dir/gateway/src/main/java/$package_path/gateway/${class_prefix}GatewayHook.java" <<EOF2
package ${module_package}.gateway;

import com.inductiveautomation.ignition.common.licensing.LicenseState;
import com.inductiveautomation.ignition.gateway.model.AbstractGatewayModuleHook;
import com.inductiveautomation.ignition.gateway.model.GatewayContext;

public class ${class_prefix}GatewayHook extends AbstractGatewayModuleHook {
    private GatewayContext context;

    @Override
    public void setup(GatewayContext context) {
        this.context = context;
    }

    @Override
    public void startup(LicenseState activationState) {
        // No-op
    }

    @Override
    public void shutdown() {
        this.context = null;
    }
}
EOF2

# shellcheck source=scripts/scaffold-parts.sh
source "$(dirname "$0")/scaffold-parts.sh"
if $with_perspective; then write_perspective; fi
if $with_scripting; then write_scripting; fi
if $with_page; then write_page; fi
if $with_perspective || $with_page; then write_web; fi
if $with_perspective || $with_scripting || $with_page; then write_gateway; fi
if $with_designer; then write_designer; fi

echo "Scaffold created at '$module_dir'"
