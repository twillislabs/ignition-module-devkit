# Pitfalls

Mistakes that compile and load. The first column of the table is what you or the user will see.

| Symptom | Cause | Section |
|---|---|---|
| Script Console: "Unexpected status code: 500" | The gateway does not know a type in the call | [Types in Designer calls](#types-in-designer-calls) |
| Designer call fails with `IllegalAccessException` | The implementation class is not public | [Types in Designer calls](#types-in-designer-calls) |
| Autocomplete shows internal functions | Something else in the script module is public | [Script functions](#script-functions) |
| `except Exception` does not catch an error | A Java exception was thrown | [Script functions](#script-functions) |
| Routes answer 404, page loads | One route was invalid, so none was mounted | [Routes and pages](#routes-and-pages) |
| Routes answer 403 to a logged-in user | The CSRF token is missing | [Routes and pages](#routes-and-pages) |
| "is not compatible with Ignition" | Built for a newer version, or for 8.x on 2027 | [Versions](#versions) |
| Old behaviour after an update | The Designer still runs the old module | [Versions](#versions) |

## Types in Designer calls

In the Designer, a script function calls the gateway over RPC. Two rules apply that a call within the gateway does not reveal:

**Register every type of your own** that is sent or returned. The gateway decodes the arguments before it switches to the module's class loader, so it cannot find an unregistered class and answers with status 500. Strings, numbers and booleans need nothing. Types that are only used inside a registered type need nothing either. Wrap a list in a record, so that its element type is known.

```java
@RpcInterface(packageId = "mymodule")
public interface MyModuleRpc {
    RpcSerializer SERIALIZER = ProtoRpcSerializer.newBuilder()
        .addGsonAdapter(Query.class, new JsonAdapter<Query>())
        .addGsonAdapter(Results.class, new JsonAdapter<Results>())
        .build();

    Results find(Query query) throws MyModuleException;

    record Query(String text, int limit) { }
    record Results(List<Result> results) { }
    record Result(String name, double value) { }
}
```

```java
/** Uses com.inductiveautomation.ignition.common.gson, not com.google.gson. */
final class JsonAdapter<T> implements JsonSerializer<T>, JsonDeserializer<T> {
    private static final Gson GSON = new Gson();

    @Override
    public JsonElement serialize(T value, Type type, JsonSerializationContext context) {
        return GSON.toJsonTree(value);
    }

    @Override
    public T deserialize(JsonElement json, Type type, JsonDeserializationContext context) {
        return GSON.fromJson(json, type);
    }
}
```

**Make the implementation class public.** The gateway calls it by reflection.

Send bytes as a Base64 string. Throw exceptions with a readable message and no cause, because the Designer may only show the innermost message.

**Test it like the gateway does.** A test that encodes and decodes in the same class loader passes even when types are missing. [testing.md](testing.md#a-call-from-the-designer) has a complete test that does not.

## Script functions

- Everything public in the script module class is offered to scripts. Keep the constructor package-private, and setup code and constants in another class.
- Describe each function in the `.properties` file: `name.desc`, `name.param.<parameter>`, `name.returns`.
- For optional or keyword arguments, use `@KeywordArgs(names, types)` with the signature `(PyObject[] args, String[] keywords)` and `PyArgParser.parseArgs`.
- Raise Python exceptions: `Py.ValueError(message)`, `Py.IOError(message)`. In Jython, `except Exception` does not catch Java exceptions.
- Do not name a function after a Python 2 keyword. `system.mymodule.print(...)` is a syntax error.
- Text can be `PyString` (bytes) or `PyUnicode`. Convert the first with `toBytes()` and the second as UTF-8.
- Return a `Dataset` for tables, made with `DatasetBuilder`, and a `PyDictionary` for single records. Build them in the script module, after the call: send your own records over the network and convert them at the end.
- Functions that use the network block their caller. Set timeouts, and tell users not to call them from a Perspective binding.

## Routes and pages

- `PermissionType.READ` only allows `GET`. Any other method needs `WRITE`. If one route breaks this rule, the gateway logs "Unable to mount routes" and mounts **none**, but the module still starts.
- Requests other than `GET` need the header `X-CSRF-Token`. `web/src/page/api.ts` sends it.
- A route that contacts a server named by the caller lets the caller reach the gateway's network. Require `WRITE`.
- Send passwords in the body, not in the URL, and keep them out of logs and `toString()`.
- Answer errors with a JSON message that the page can show.
- React, react-redux and `@inductiveautomation/ignition-web-ui` come from the gateway. Do not bundle them; a second React breaks hooks. Declare the components you use in `provided.d.ts`.
- Give inputs and links their own styles, and check the page in the browser.

## Perspective components

- The component ID must be the same in Java and TypeScript, and registered in `web/src/index.ts`, the gateway hook and the Designer hook.
- Spread `{...emit()}` on the outermost element, or layout, styles and events do not work.
- The version of `@inductiveautomation/perspective-client` follows Ignition: `2.1.x` for 8.1.x, `2.3.x` for 8.3.x, the same number for 2027. Change it together with `ignitionVersion`.

## Versions

- `ignitionVersion` in `gradle.properties` is the oldest version that the module runs on, and what it is compiled against. It also selects Java 17 or 25 and the test gateway.
- For 8.x and 2027, build the same source twice with different values. Both builds write to the same file, so copy the first one away.
- The Designer loads modules when it starts. After every update, it must be closed and opened again.
- Never let one gateway's data be used by a newer version and then an older one. Ignition upgrades it and cannot go back.
