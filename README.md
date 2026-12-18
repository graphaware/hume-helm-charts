<!--- app-name: Hume -->

# Hume — Helm Chart by GraphAware

[Hume](https://www.graphaware.com/products/hume/) is an enterprise graph analytics platform that lets teams build, explore, and operationalize graph-based intelligence on top of Neo4j.

This repository contains the official Helm charts for deploying Hume on Kubernetes.

> **Which branch to read:** `main` holds the next chart under development (`-dev` versions); its README and docs can describe options that are not released yet. For the charts and documentation that match your release, use the `support/<major.minor>` branch of your Hume line: `support/3.3` for chart 3.3.x, which deploys Hume 3.3.

---

## Prerequisites

- Kubernetes 1.19+
- Helm 3.2.0+
- A GraphAware account with access to `docker.graphaware.com`
- A Hume licence key

> Neo4j is **not** included in the chart. You must provision it separately.

> **Chart version:** the commands below install `3.3.0`, which deploys Hume 3.3 (see [Hume versions](#hume-versions)). Upgrading from an earlier chart? Read the [upgrade notes](docs/installation/upgrade-guide.md#v330) first: Maestro users must make changes before upgrading. Always use a released version (no `-dev`/`-SNAPSHOT` suffix): `-dev` charts are development builds published from `main`.

---

## Quick Install

This walks through a local/evaluation setup with port-forwarding — no ingress or domain required. For a full walkthrough with pod-readiness checks and verification steps, see the [Quick Start guide](docs/getting-started/quick-start.md).

**1. Log in to the Helm registry**

```bash
helm registry login -u '<username>' -p '<password>' docker.graphaware.com
```

**2. Create a namespace and image pull secret**

```bash
kubectl create namespace hume

kubectl create secret docker-registry graphaware-docker-creds \
  --docker-server='docker.graphaware.com' \
  --docker-username='<username>' \
  --docker-password='<password>' \
  -n hume
```

**3. (Optional) Pre-load your licence key**

```bash
kubectl create secret generic hume-licence \
  --from-literal=hume.licence.key=<content-of-your-b64-file> \
  -n hume
```

If omitted, Hume will prompt you to upload the licence on first login.

**4. Install**

```bash
helm install hume oci://docker.graphaware.com/public/hume --version 3.3.0 -n hume
```

**5. Wait for pods to be ready**

```bash
kubectl get pods -n hume -w
```

All pods should reach `Running` within a few minutes (the API pod may restart once while waiting for the database — this is expected).

**6. Access the UI (local / no ingress)**

```bash
kubectl port-forward service/hume-web 8081:8081 -n hume &
kubectl port-forward service/hume-api 8080:8080 -n hume &
```

Open [http://localhost:8081](http://localhost:8081) and log in with `admin@hume.k8s` / `password`.

> **For evaluation only.** This setup uses default admin credentials, embedded PostgreSQL with no replication, and no TLS. It is not suitable for production. Change the default admin credentials before exposing Hume externally, and see [Basic Installation](docs/installation/basic-installation.md) for a production-ready setup.

---

## Documentation

The full documentation lives in [`docs/`](./docs/index.md).

| I want to… | Go to |
|---|---|
| Understand what gets deployed | [Architecture Overview](docs/getting-started/architecture.md) |
| Run Hume locally in minutes | [Quick Start](docs/getting-started/quick-start.md) |
| Deploy to a real cluster with ingress | [Prerequisites](docs/getting-started/prerequisites.md) → [Basic Installation](docs/installation/basic-installation.md) |
| Configure AWS ALB or Nginx ingress | [Ingress](docs/configuration/ingress.md) |
| Connect to an external PostgreSQL | [Databases](docs/configuration/databases.md) |
| Set up SSO with Keycloak | [Authentication](docs/configuration/authentication.md) |
| Enable LLM integration | [Maestro](docs/optional-services/maestro.md) |
| Enable alerting | [Alerting](docs/optional-services/alerting.md) |
| Choose a chart, or run a specific Hume patch | [Hume versions](#hume-versions) → [Versions guide](docs/installation/versions.md) |
| Upgrade from a previous version | [Upgrade Guide](docs/installation/upgrade-guide.md) |
| Set up monitoring with Prometheus | [Monitoring](docs/production/monitoring.md) |
| Diagnose a broken deployment | [Troubleshooting](docs/operations/troubleshooting.md) |
| See all configuration parameters | [Values Reference](docs/reference/values-hume-helm.md) |

---

## Charts

| Chart | Description |
|---|---|
| `hume-helm` | Core platform: Web, API, Orchestra, EventStore, Media, Maestro |
| `hume-alerting` | Alerting engine: Controller, Operator, Kafka (separately licensed) |

```bash
# Install a specific version
helm install hume oci://docker.graphaware.com/public/hume --version 3.3.0 -n hume -f values.yaml

# Upgrade
helm upgrade hume oci://docker.graphaware.com/public/hume --version 3.3.0 -n hume -f values.yaml

# Uninstall (PVCs are retained)
helm uninstall hume -n hume
```

---

## Hume versions

**Chart `X.Y.*` deploys Hume `X.Y.*`.** The chart's MAJOR.MINOR is the Hume release line. Its PATCH is the chart's own: it moves when the chart changes, not when Hume ships a patch. Chart 3.3.8 deploying Hume 3.3.1 by default is normal: 3.3.1 is the latest Hume 3.3 patch that chart was tested with.

So you never need a compatibility table. Pick the latest chart of your Hume line, and choose the Hume patch in your values if the default is not the one you want:

| You want | Install | Set in your values |
|---|---|---|
| The latest tested Hume 3.3 | The latest 3.3.x chart | Nothing |
| A specific Hume 3.3 patch, e.g. 3.3.1 | The latest 3.3.x chart | `global.humeVersion: "3.3.1"` |

**Set the version once, for every component:**

```yaml
global:
  humeVersion: "3.3.1"
```

This sets Web, API, Orchestra, EventStore, Media, Maestro and, when enabled, the Alerting controller and operator. If the chart is a dependency of your own chart, put `global` at the top level of your values, not under `hume:`; Helm passes it down to both charts.

Things to know:

- **Use `global.humeVersion`, not one `image.tag` per component.** Per-component tags (often repeated with a YAML anchor) miss components added in later releases and cannot be overridden from a second values file or `--set`. Keep `<component>.image.tag` for running one component on a different build, such as a hotfix or preview image: it wins over `global.humeVersion`, accepts any tag, and stays in force through upgrades until you remove it.
- **Other release lines are refused.** A 3.3 chart fails to render with `humeVersion: "3.4.0"`, because its templates are written for Hume 3.3. Install a 3.4 chart instead.
- **A pinned version survives chart upgrades.** Upgrading the chart keeps your `humeVersion`; the install notes say when a version is pinned. Update or remove it when you want the chart's newer default.
- **`helm list` does not show the version you run.** Its `APP VERSION` is the chart's default. Check the pods: `kubectl get pods -n hume -L app.kubernetes.io/version`.

The top-level `appVersion` value used by earlier charts still works, but is deprecated: rename it to `global.humeVersion`. Details and examples: [Versions guide](docs/installation/versions.md).

---

## Deployment Scenarios

The [`deployment-scenarios/`](./deployment-scenarios/) directory contains ready-to-use values files for common setups:

| Scenario | Description |
|---|---|
| `external-persistence/` | External PostgreSQL and Keycloak |
| `hume-sso-keycloak/` | SSO with internal Keycloak |
| `orchestra-cluster/` | Orchestra in cluster mode with Prometheus monitoring |
| `maestro/` | Maestro with OpenAI |
| `initial-api-key/` | Pre-configured API key for automation |

---

## License

Copyright &copy; 2022 GraphAware

Licensed under the Apache License, Version 2.0. See [LICENSE](http://www.apache.org/licenses/LICENSE-2.0) for details.
