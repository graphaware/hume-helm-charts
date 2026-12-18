# Upgrading Hume

This page covers the safe upgrade procedure and version-specific notes for every release that includes breaking changes.

**Always read the version-specific notes for your target version before running any upgrade command.**

---

## General Upgrade Procedure

Follow these steps for every upgrade, then check the version-specific notes below for any additional actions.

**1. Read the version-specific notes for your target version** (see below).

**2. Pull the chart and inspect what changed:**

```bash
helm pull oci://docker.graphaware.com/public/hume --version <target-version> --untar
```

**3. Diff your existing values against the new defaults:**

```bash
diff my-values.yaml hume/values.yaml
```

Look for any new keys you need to set, and any keys that have been renamed or removed.

If your values set `global.humeVersion`, decide whether to keep it: a pinned Hume version stays in force when you upgrade the chart. When you move to a new release line (for example 3.3 to 3.4), update or remove it in the same change, as the chart refuses a version from another line. See [Hume Versions](versions.md).

**4. Dry-run the upgrade:**

```bash
helm upgrade hume oci://docker.graphaware.com/public/hume \
  --version <target-version> \
  -n hume \
  -f my-values.yaml \
  --dry-run
```

Review the diff output. If it errors or shows unexpected changes, do not proceed.

**5. Run the upgrade:**

```bash
helm upgrade hume oci://docker.graphaware.com/public/hume \
  --version <target-version> \
  -n hume \
  -f my-values.yaml
```

**6. Watch the rollout:**

```bash
kubectl rollout status deployment/hume-api -n hume
kubectl rollout status statefulset/hume-orchestra -n hume
```

---

## Version-Specific Notes

---

### v3.3.0

Chart 3.3.0 deploys Hume 3.3. If you do not run Maestro, the upgrade needs no action: read
[Changes for every installation](#changes-for-every-installation) and run the general procedure. If you run Maestro,
Hume 3.3 changes how it works: it processes queries asynchronously, stores them in PostgreSQL and validates the user's
token on every call. Make the changes below **before** you upgrade, or Maestro will not start or not answer.

#### If you run Maestro: required changes

**1. Give Maestro a PostgreSQL database.** The chart refuses to render Maestro without one.

```yaml
postgresqlMaestro:
  enabled: true      # bundled database; change its default password in production
```

or point it to an existing server (the user needs `CREATE` on the schema):

```yaml
customMaestroPostgresql:
  global:
    postgresql:
      auth:
        hostname: 'my-postgres.example.com'
        database: 'maestro'
        username: 'maestro'
      secretRef:
        existingSecret: 'maestro-db-credentials'
        passwordSecretKey: 'password'
```

**2. Check security.** Hume API forwards the user's token and Maestro validates it.

- **Keycloak**: nothing to do. The chart gives Maestro the same realm, client and Keycloak URL as Hume API.
- **Native security**: Maestro must verify tokens signed by Hume API. Set the same `hume.security.native.jwt.key`
  in both `api.env` and `maestro.env`; the chart does not set it for you.
- If you changed `hume.security.api-key`, set the same value in `api.env`, `media.env` and `maestro.env`.

**3. Keep Hume Media enabled.** Maestro checks the user's access to the workspace through Hume Media before every
query. The chart wires this automatically and refuses to render Maestro with `api.media.enabled: false`.

**4. Check the Remote API.** Maestro requires `api.remoteApi.enabled: true`, as before.

**5. Review your agent configuration**, if you customised it:

- The chart now registers Maestro as an asynchronous `MAESTRO` agent, which Deep Read and the intent selector need.
  Nothing to do unless you pin Hume API to a version older than 3.3: then set `maestro.agent.implementation: CUSTOM`,
  or Hume API skips the agent and reports that no agent is configured.
- If you supply your own agent ConfigMap through `maestro.primaryConfigMapRef`, convert it to the `MAESTRO` layout
  (see [Maestro](../optional-services/maestro.md#agent)) or keep it as a `CUSTOM` agent. Hume API 3.3 checks agents
  at startup: it skips invalid ones, and **fails to start** if a `MAESTRO` agent has no matching
  `hume.maestro.clients` block.
- The same applies to extra agents in `maestro.additionalConfigMapRef`.

#### If you run Maestro: what changes on upgrade

- **Agent ConfigMap renamed** from `api-maestro-primary-configmap` to `<fullname>-api-maestro-primary-configmap`
  (`hume-api-maestro-primary-configmap` by default). Helm creates the new one and deletes the old one, and the
  Hume API pods restart once. If you set `maestro.primaryConfigMapRef: 'api-maestro-primary-configmap'` explicitly,
  it still means the chart's own ConfigMap.
- **Service type:** the Maestro Service changes from `NodePort` to `ClusterIP` in place. Nothing outside the cluster
  should call Maestro, and its embedding endpoints are unauthenticated. Set `maestro.service.type: NodePort` to keep
  the old behaviour.
- **Renamed values:** `maestro.ollama.base-url`, `maestro.azure-openai.*` and `maestro.log-llm-requests` are now
  `maestro.ollama.baseUrl`, `maestro.azureOpenai.*` and `maestro.logLlmRequests`. The old keys keep working and
  take precedence; `helm upgrade` prints a warning listing the ones still in your values. Rename them when convenient.
- **Metrics:** `maestro.metrics.serviceMonitor.enabled: true` now creates a ServiceMonitor. Before, it did nothing.
- **Deep Read** is new and off by default. See [Maestro](../optional-services/maestro.md#deep-read-optional-beta).
- **Ask the Docs** can now be configured through the chart (`maestro.askTheDocs`), off by default. Maestro offers it
  in the intent selector either way, and without it every Ask the Docs question fails. If you set
  `maestro.askthedocs.neo4j.*` through `maestro.env`, move them to `maestro.askTheDocs` and the password to a Secret.
  See [Maestro](../optional-services/maestro.md#ask-the-docs-optional).

#### Changes for every installation

- **Startup probes now wait 30 s** before their first check on Hume API, EventStore and Maestro. The delay was
  configured but never applied. No action needed: the startup budget is unchanged, pods only report ready slightly later.
- **`initialKey` moved back** under `api.remoteApi.initialKey`. If your values set `api.media.initialKey`, it was
  never read: move it under `api.remoteApi` if you meant to create an initial API key, or delete it.
- **Alerting** (`alerting.enabled: true`): the controller liveness probe gets its intended 20 s initial delay.

#### Verify

```bash
kubectl rollout status deployment/hume-api -n hume
kubectl rollout status deployment/hume-maestro -n hume
kubectl logs deployment/hume-api -n hume | grep -i "maestro"     # agent registered, no skipped agents
kubectl logs deployment/hume-maestro -n hume | tail -50          # database migrations ran, no startup errors
```

Then open the Maestro panel in Hume and ask a question in a workspace.

---

### v3.0.0

- EventStore and Media are now enabled by default (`enabled: true`). If you were previously managing these services externally and passing `enabled: false` to suppress the embedded deployments, that explicit setting remains necessary — it will not be overridden by the new default.
- `api.media.enabled` and `api.media.uri` now default to `true` / `http://hume-media:8008`. If you were running without Media, add `api.media.enabled: false` to prevent the API from trying to connect to a service that isn't there.
- Review all values keys against the `hume/values.yaml` from the 3.0.0 chart. Run the diff step above.

---

### v2.27.0 — BREAKING

> **This version requires manual resource deletion before upgrading.**

Kubernetes/Helm label standardization changed the `.spec.selector` labels on all Deployments and StatefulSets. Helm cannot patch immutable selectors in-place — if you run `helm upgrade` directly, it will fail.

**You must delete the affected Deployments and StatefulSets first.** The Helm release itself is NOT deleted. PVCs and their data are NOT deleted.

```bash
# Delete all Deployments and StatefulSets in the hume namespace
kubectl delete deployment hume-api hume-web -n hume
kubectl delete statefulset hume-orchestra postgresql-core postgresql-orchestra -n hume

# If EventStore was enabled in your installation:
kubectl delete deployment hume-eventstore -n hume
kubectl delete statefulset postgresql-eventstore -n hume

# If Media was enabled:
kubectl delete statefulset hume-media postgresql-media -n hume

# Now run the upgrade — Helm recreates all resources with the new labels
helm upgrade hume oci://docker.graphaware.com/public/hume \
  --version 2.27.0 \
  -n hume \
  -f my-values.yaml
```

**Additional changes in v2.27.0:**

- Bitnami Docker images migrated to `docker.graphaware.com/mirror/bitnami/`. If you are running in an air-gapped environment, update your image mirror to source from the GraphAware registry rather than docker.io.

- Keycloak chart bumped to `14.4.0` and Keycloak image to `v21`. If you use Keycloak SSO (`keycloak.internal.enabled: true`), review any Keycloak-specific values for renamed keys before upgrading.

- Pod anti-affinity rules added for `hume-api`, `hume-orchestra`, and alerting services. No action required, but note that single-node clusters (e.g., minikube) may show pods in `Pending` if anti-affinity cannot be satisfied.

---

### v2.26.1 — BREAKING

The default values for `postgresqlEventstore.enabled` and `postgresqlMedia.enabled` changed from `true` to `false`.

If your existing installation relied on the previous implicit default of `true` for these databases but you did not have them explicitly set in your values file, the databases will be removed on upgrade.

Add these to your values file explicitly before upgrading:

```yaml
postgresqlEventStore:
  enabled: true

postgresqlMedia:
  enabled: true
```

---

### v2.26.0

- Media StatefulSet added. If upgrading from 2.25.x and you want to enable Media for the first time, ensure a StorageClass is available and set:

  ```yaml
  media:
    enabled: true
  postgresqlMedia:
    enabled: true
  ```

---

### v2.19.0

- Zookeeper-less Orchestra clustering introduced. If you were using a previous custom clustering configuration, update your Orchestra values to use the new cluster mode:

  ```yaml
  orchestra:
    cluster:
      enabled: true
    deployment:
      replicas: 3
  ```

  The old zookeeper-based approach is no longer supported.

---

## Rollback

If an upgrade fails or causes unexpected issues:

```bash
helm rollback hume -n hume
```

This reverts to the previous Helm release revision. Check `helm history hume -n hume` to see available revisions.

> Rolling back does not restore database schema migrations applied by the new version. If the upgrade ran database migrations, a rollback may require restoring from a database backup. Always take a database backup before upgrading production.

---

## Next Steps

- [Basic Installation](basic-installation.md) — Installation reference
- [Backup and Restore](../production/backup-restore.md) — Take a database backup before upgrading
- [Troubleshooting](../operations/troubleshooting.md) — What to do if the upgrade fails
