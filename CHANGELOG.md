# 3.3.0

- Maestro is registered on Hume API as an asynchronous `MAESTRO` agent by default, which Deep Read and the intent selector need. Configure it under `maestro.agent`; the chart refuses client timeouts that do not fit `asyncResultTimeoutMs`. For Hume API older than 3.3, set `maestro.agent.implementation: CUSTOM` to keep the synchronous `/chat` agent.
- Maestro values renamed to camelCase: `maestro.ollama.baseUrl`, `maestro.azureOpenai.*`, `maestro.logLlmRequests`. The old hyphenated keys still work and win when set; the install notes list any still in use.
- Optional Deep Read support under `maestro.deepRead` (off by default) and shared embedding provider connections under `maestro.embeddings`. The chart refuses to render Deep Read with incomplete Neo4j or embedding settings.
- Maestro is pointed at Hume Media (`api.media.uri`, `media.security.apiKey`), which it uses to check workspace access before every query. Without it every query failed. Maestro now requires `api.media.enabled`.
- [Breaking change]: Maestro 3.3 requires PostgreSQL. Enable `postgresqlMaestro.enabled` or configure `customMaestroPostgresql`; the chart fails to render when Maestro is enabled without either.
- The Maestro agent ConfigMap is now prefixed with the release fullname (`hume-api-maestro-primary-configmap` by default) so several releases can share a namespace. `maestro.primaryConfigMapRef` now defaults to empty; the old value `api-maestro-primary-configmap` is still accepted and means the chart's own ConfigMap.
- The Maestro Service now defaults to `ClusterIP` instead of `NodePort`: only Hume API calls Maestro. Set `maestro.service.type: NodePort` to keep the previous behaviour.
- Fix: the `initialKey` defaults sat under `api.media` instead of `api.remoteApi`, so enabling `api.remoteApi.enabled` (required by Maestro) without a full `initialKey` block failed to render. They are back under `api.remoteApi.initialKey`; `api.media.initialKey` was never read and can be removed from values files.
- Maestro validates the user token forwarded by Hume API, configured with the same `keycloak.*` settings as Hume API and Hume Media.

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
