# Unreleased

**Hume version**

- New `global.humeVersion` sets the Hume version of every component in one place: Web, API, Orchestra, EventStore, Media, Maestro and, through the shared `global`, the Alerting controller and operator. A component's own `image.tag` still wins. See [Hume Versions](docs/installation/versions.md).
- The chart refuses a Hume version from another MAJOR.MINOR line (chart 3.3.x deploys Hume 3.3.x only). `global.allowVersionMismatch: true` bypasses the check; unsupported.
- The `app.kubernetes.io/version` label shows the Hume version deployed. Before, it always showed the chart's default, even when the version was overridden.
- The install notes show the Hume version deployed, say when it is pinned in your values, and list any per-component image tags in use.
- The top-level `appVersion` value is deprecated in favour of `global.humeVersion`. It still works when `global.humeVersion` is empty; it never reached the Alerting chart.

**Chart development**

- Test values files no longer hardcode Hume versions: `_tests/lint.sh` replaces `@HUME_LINE@` and `@HUME_OTHER_LINE@` from `Chart.yaml`, so tests keep passing across release lines.
- `_tests/lint.sh` checks that both charts carry the same `appVersion`, that `hume` depends on the `hume-alerting` version in this repository, and that the chart's MAJOR.MINOR matches the Hume line it deploys.
- Removed `deployment-scenarios/app-version-override`, which overrode the version with Hume 2.20; `_tests/version-*.yml` cover the override now.

# 3.3.0

Chart release for Hume 3.3. See the [3.3.0 upgrade notes](docs/installation/upgrade-guide.md#v330) before upgrading.

**Breaking changes (Maestro only)**

- [Breaking change]: Maestro 3.3 requires PostgreSQL. Enable `postgresqlMaestro.enabled` or configure `customMaestroPostgresql`; the chart fails to render when Maestro is enabled without either.
- [Breaking change]: Maestro is registered on Hume API as an asynchronous `MAESTRO` agent by default, which Deep Read and the intent selector need. Hume API older than 3.3 does not know this protocol: set `maestro.agent.implementation: CUSTOM` to keep the synchronous `/chat` agent.
- [Breaking change]: Maestro requires Hume Media (`api.media.enabled`), which it uses to check workspace access before every query. The chart fails to render Maestro without it.

**Maestro**

- Maestro validates the user token forwarded by Hume API, configured with the same `keycloak.*` settings as Hume API and Hume Media, and resolves the submitting user's roles through the Hume API security server.
- Maestro is pointed at Hume Media (`api.media.uri`, `media.security.apiKey`). Before, it called `localhost:8008` and every query failed.
- New `maestro.agent` values (`implementation`, `name`, `connectTimeoutMs`, `readTimeoutMs`, `asyncResultTimeoutMs`). The chart refuses client timeouts that do not fit `asyncResultTimeoutMs`.
- Optional Deep Read support under `maestro.deepRead` (off by default), with shared embedding provider connections under `maestro.embeddings`. The chart refuses to render Deep Read with incomplete Neo4j or embedding settings, or with a `CUSTOM` agent.
- Optional Ask the Docs support under `maestro.askTheDocs` (off by default): Maestro answers questions about Hume from the documentation graph, read from a Neo4j 2026.09+ database behind the `documentation.ai` alias. The chart refuses to render it with incomplete Neo4j settings. Before, the chart could not configure it, and Ask the Docs questions failed.
- New Maestro ServiceMonitor, created when `maestro.metrics.enabled` and `maestro.metrics.serviceMonitor.enabled` are set. The values existed before, but no template used them.
- The Maestro agent ConfigMap is now prefixed with the release fullname (`hume-api-maestro-primary-configmap` by default) so several releases can share a namespace. `maestro.primaryConfigMapRef` now defaults to empty; the old value `api-maestro-primary-configmap` is still accepted and means the chart's own ConfigMap.
- The Maestro Service now defaults to `ClusterIP` instead of `NodePort`: only Hume API calls Maestro. Set `maestro.service.type: NodePort` to keep the previous behaviour.
- Maestro values renamed to camelCase: `maestro.ollama.baseUrl`, `maestro.azureOpenai.*`, `maestro.logLlmRequests`. The old hyphenated keys still work and win when set; the install notes list any still in use.
- Explicit `maestro.resources: {}` default, so the pod no longer renders `resources: null`.

**Fixes**

- Startup probe delays were ignored for Hume API, EventStore and Maestro: the templates read the misspelled `inititalDelaySeconds`. The 30 s `initialDelaySeconds` from the values now applies; a legacy `inititalDelaySeconds` in your values still works.
- `hume-alerting`: the controller liveness probe rendered without its initial delay, because of the reverse typo in the chart values. It now gets the intended 20 s.
- The `initialKey` defaults sat under `api.media` instead of `api.remoteApi`, so enabling `api.remoteApi.enabled` (required by Maestro) without a full `initialKey` block failed to render. They are back under `api.remoteApi.initialKey`; `api.media.initialKey` was never read and can be removed from values files.

**Chart development**

- CI lints and renders both charts on every branch against `deployment-scenarios/` and `_tests/` (`_tests/lint.sh`), including assertions on the rendered output. Without registry credentials it checks the Hume templates only.

# 2.28.1

- Enable the `media` statefulset to scale up to more than 1 replica.

# 2.28.0

- Upgraded services to 2.28.0

# 2.27.5

# 2.27.4

# 2.27.0

- [Breaking change] : Kubernetes/Helm labels standardization. This change requires manual deletion of all deployments and statefulsets because of `.spec.selector` labels change.
- [Breaking change]: Because of recent Bitnami [update](https://github.com/bitnami/charts/issues/35164) we have migrated all Bitnami 3rd party Docker images and Helm charts to our Docker registry.
- Added pod anti affinity for hume-api, hume-orchestra and hume-alerting services.
- Bumped Keycloak helm chart to `14.4.0` and Keycloak image version to `21`.
- Extended web deployment with options to add custom nginx headers. Below an example of values for `web.extraHeaders`.
    ```
    extraHeaders:
      - add_header X-Custom1 "custom header 1";
      - add_header X-Custom2 "custom header 2";
    ```

# 2.26.1

- [Breaking change] : The `postgresqlEventstore.enabled` value is now `false` by default, this prevents an orphan postgresql server to be deployed even if the eventstore service itself was disabled.
- [Breaking change] : The `postgresqlMedia.enabled` value is now `false` by default, this prevents an orphan postgresql server to be deployed even if the media service itself was disabled.
- Add Maestro deployment

# 2.26

- Added hume-media statefulset.
- Added `extraConfigMaps` to hume-api for providing externally created configmaps to the api environment.

# 2.25 

# 2.25.2

- Fixed an issue where the `app.kubernetes.io/component` label would be duplicated when metrics were enabled, this is now fixed by using a custom label `obs.hume.k8s.io/component` for referencing the service in service monitors.

## 2.25.0
- Added support for `volumes` in eventstore deployment.

# 2.19.0-SNAPSHOT

- Added support for Prometheus service monitor.
- Added support for zookeeper less Orchestra clustering.
- Added support for overriding app version for all services in values.yml.

# 2.18

- Moved `alerting.client.enabled` to `api-configmap`.
- Support for `remote api initial key creation` and `initial key token` from existing secret.
- Upgrade app version to 2.18.0.
