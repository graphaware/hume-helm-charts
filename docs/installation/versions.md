# Hume Versions and Chart Versions

This page explains which chart to install for the Hume version you want, how to run a specific Hume patch release, and how to check what is actually running.

---

## The rule

**Chart `X.Y.*` deploys Hume `X.Y.*`.**

- The chart's **MAJOR.MINOR** is the Hume release line it deploys. Chart 3.3.x deploys Hume 3.3; chart 3.4.x deploys Hume 3.4.
- The chart's **PATCH** belongs to the chart. It changes when the chart changes (a template fix, a new option) or when the chart's default Hume version moves to a newer patch. It does **not** follow Hume's patch number.

So chart 3.3.8 can deploy Hume 3.3.1 by default. That is expected: 3.3.1 is the latest Hume 3.3 patch that chart release was tested with. You never need a table mapping chart patches to Hume patches: install the latest chart of your Hume line, and choose the Hume patch in your values if the default is not the one you want.

| You want | Install | Set in your values |
|---|---|---|
| The latest tested Hume 3.3 | The latest 3.3.x chart | Nothing |
| A specific Hume 3.3 patch, e.g. 3.3.1 | The latest 3.3.x chart | `global.humeVersion: "3.3.1"` |
| Hume 3.4 | A 3.4.x chart | Nothing, or `global.humeVersion` for a specific 3.4 patch |

To see which Hume version a chart release deploys by default:

```bash
helm show chart oci://docker.graphaware.com/public/hume --version 3.3.0 | grep appVersion
```

Always use a released chart. Versions with a `-dev` or `-SNAPSHOT` suffix are development builds.

---

## Setting the Hume version

Set it once, under `global`:

```yaml
global:
  humeVersion: "3.3.1"
```

This sets the image of every Hume component: Web, API, Orchestra, EventStore, Media, Maestro and, when `alerting.enabled` is set, the Alerting controller and operator. It also sets the `app.kubernetes.io/version` label on every Hume resource.

Leave it empty to run the chart's default (its `appVersion`).

### If the chart is a dependency of your own chart

Put `global` at the top level of **your** chart's values, not under the `hume:` key. Helm passes `global` values down to every subchart, so it reaches `hume` and, through it, `hume-alerting`:

```yaml
# values.yaml of your umbrella chart
global:
  humeVersion: "3.3.1"

hume:
  baseDomain: example.com
  # ...
```

### Moving away from per-component tags

If your values set every `image.tag` to the same version, often through a YAML anchor:

```yaml
hume:
  humeVersion: &humeVersion "3.3.0"   # read by nothing in the chart; only holds the anchor
  api:
    image:
      tag: *humeVersion
  web:
    image:
      tag: *humeVersion
  # ... one entry per component
```

replace it with `global.humeVersion` and remove the tags. The anchor approach has three problems:

- YAML anchors are expanded when the file is read, inside that file only. A second values file (`-f prod.yaml`) or `--set` that changes `humeVersion` does not change any image.
- A component the list misses, including one added in a later chart release, silently runs the chart's default version instead of yours.
- The `app.kubernetes.io/version` labels still show the chart's default version.

Your existing tags keep working, because a component's own tag always wins. You can switch the next time you edit those values.

### Running one component on a different build

To run one component on another image, for example a hotfix or preview build GraphAware provided, set that component's tag:

```yaml
global:
  humeVersion: "3.3.1"
api:
  image:
    tag: "3.3.1-hotfix1"
```

The order is: the component's `image.tag`, then `global.humeVersion`, then the chart's `appVersion`.

- **Any tag is accepted.** The release-line check applies to `global.humeVersion` only, so a tag that is not a version number (`maestro.image.tag: preview-build`, for example) works.
- **Only the tag changes.** The image is still `humeCoreBaseRepository` + `<component>.image.name`. If the build is published under another name or registry, set `<component>.image.name` or `humeCoreBaseRepository` too.
- **The version label does not follow it.** The component's `app.kubernetes.io/version` label still shows `global.humeVersion`; only the pod's image shows the tag. See [Checking what is running](#checking-what-is-running).
- **It stays in force through later upgrades.** Remove it once the fix ships in a regular release. The install notes list every component tag in use.

The component tags are `web`, `api`, `orchestra`, `eventstore`, `media`, `maestro` (`<component>.image.tag`) and, for Alerting, `hume-alerting.controller.image.tag` and `hume-alerting.operator.image.tag`.

---

## Versions from another release line are refused

A chart only supports the Hume line it was written for: Hume 3.4 may need configuration keys, services or database settings that a 3.3 chart does not render. The chart therefore refuses a `global.humeVersion` from another MAJOR.MINOR line:

```
Error: execution error at (...): Hume version "3.4.0" is not supported by this chart:
chart 3.3.2 deploys Hume 3.3.x only. Install the chart from the same MAJOR.MINOR line
as the Hume version, or set global.allowVersionMismatch: true to deploy it anyway (unsupported).
```

Install a chart from the matching line instead. `global.allowVersionMismatch: true` bypasses the check, for testing a pre-release or for a migration GraphAware support has asked you to perform. Deployments that use it are not supported.

---

## Upgrading when you have pinned a version

A `global.humeVersion` in your values stays in force when you upgrade the chart. Upgrading from chart 3.3.1 to 3.3.5 with `humeVersion: "3.3.1"` in your values installs the chart's template fixes but keeps Hume 3.3.1.

That is usually what you want in production, where the Hume version should change only when you decide. But do not forget the pin is there: after an install or upgrade, the notes print the Hume version and whether it is pinned.

```
Hume version: 3.3.1 (overridden: chart 3.3.5 defaults to 3.3.4)
This version is pinned in your values. Upgrading the chart will NOT change it: update or remove
global.humeVersion when you upgrade.
```

When you move to a new release line (3.3 to 3.4), update or remove `global.humeVersion` in the same change as the chart version. The chart refuses the old pin otherwise.

---

## Checking what is running

Do not rely on `helm list` for this. Its `APP VERSION` column shows the chart's default `appVersion`, not the version set in your values.

Check the pods instead:

```bash
# Hume version, from the label the chart sets
kubectl get pods -n hume -L app.kubernetes.io/version

# Exact image of every container, including per-component tags
kubectl get pods -n hume -o custom-columns='POD:.metadata.name,IMAGES:.spec.containers[*].image'
```

The label reflects `global.humeVersion`; a component running on its own `image.tag` shows that tag only in its image.

---

## Deprecated: top-level `appVersion`

Earlier charts read a top-level `appVersion` value for the same purpose. It still works when `global.humeVersion` is empty, and the install notes warn when it is in use. Rename it to `global.humeVersion`: the top-level key does not reach the Alerting chart, so Alerting stayed on the chart's default version.

---

## Next Steps

- [Upgrade Guide](upgrade-guide.md): procedure and version-specific notes
- [Values Reference](../reference/values-hume-helm.md#global): `global.humeVersion` and the image values
