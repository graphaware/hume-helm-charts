# Maestro

Maestro is Hume's optional AI integration layer, bridging the Hume UI to large language models to enable natural-language graph queries, AI-powered entity extraction, and conversational graph exploration.

---

## Prerequisites

Maestro requires the Remote API and Hume Media:

```yaml
api:
  remoteApi:
    enabled: true
  media:
    enabled: true   # the default
```

Before every query, Maestro checks that the user has VIEW access to the workspace the question was asked from,
against Hume Media; if the check cannot be made, the query fails. The chart points Maestro at `api.media.uri` with
`media.security.apiKey`, and refuses to render if `api.media.enabled` is false.

---

## Choose a Model Provider

Maestro supports three LLM providers. Select one and configure it as shown below.

### Ollama (Local, On-Cluster)

Use Ollama to run models locally without sending data to external APIs — ideal for air-gapped environments or data-sensitive deployments.

```yaml
maestro:
  enabled: true
  model:
    provider: ollama
  ollama:
    baseUrl: 'http://ollama:11434'   # URL of your Ollama service

api:
  remoteApi:
    enabled: true
```

> **Note:** Ollama is not included in the Hume Helm chart. You must deploy it separately. The [Ollama Helm chart](https://artifacthub.io/packages/helm/ollama-helm/ollama) is a common choice.

### OpenAI

```yaml
maestro:
  enabled: true
  model:
    provider: openai
  openai:
    apiKey:
      secretKeyName: 'openai-secret'   # name of the Kubernetes Secret
      secretKeyRef: 'api-key'          # key within that Secret

api:
  remoteApi:
    enabled: true
```

Create the secret holding your OpenAI API key:

```bash
kubectl create secret generic openai-secret \
  --from-literal=api-key='<your-openai-api-key>' \
  -n hume
```

### Azure OpenAI

```yaml
maestro:
  enabled: true
  model:
    provider: azure-openai
  azureOpenai:
    deployment:
      name: 'gpt-4o'                              # your Azure OpenAI deployment name
    endpoint: 'https://<resource>.openai.azure.com/'
    apiKey:
      secretKeyName: 'azure-openai-secret'
      secretKeyRef: 'api-key'

api:
  remoteApi:
    enabled: true
```

Create the secret:

```bash
kubectl create secret generic azure-openai-secret \
  --from-literal=api-key='<your-azure-openai-api-key>' \
  -n hume
```

---

> **Renamed in 3.3:** `maestro.ollama.base-url`, `maestro.azure-openai.*` and `maestro.log-llm-requests` are now
> `maestro.ollama.baseUrl`, `maestro.azureOpenai.*` and `maestro.logLlmRequests`. The old keys still work, and take
> precedence when set; `helm install`/`upgrade` prints a warning listing them.

---

## PostgreSQL

Since 3.3 Maestro stores conversations, queries and its query work queue in PostgreSQL and runs its own
Liquibase migrations on startup. Enable the bundled database:

```yaml
postgresqlMaestro:
  enabled: true
```

or point Maestro to an existing server (the user needs `CREATE` on the schema):

```yaml
customMaestroPostgresql:
  global:
    postgresql:
      auth:
        hostname: 'my-postgres.example.com'
        servicePort: 5432
        database: 'maestro'
        username: 'maestro'
      secretRef:
        existingSecret: 'maestro-db-credentials'
        passwordSecretKey: 'password'
```

---

## Security

Hume API forwards the user's token with every Maestro call, and Maestro validates it:

- **Keycloak** (`keycloak.useKeycloak.enabled: true`) - configured like Hume API and Hume Media, from the same
  `keycloak.realm`, `keycloak.client` and Keycloak URL; Maestro validates tokens against the realm's JWKS endpoint.
- **Native security** - Maestro verifies the tokens signed by Hume API, so it needs Hume API's signing secret.
  The chart does not provide it: set the same value as `hume.security.native.jwt.key` on both services
  (`api.env` and `maestro.env`). Otherwise Hume API generates its own secret and keeps it in its database.

Queries are processed asynchronously. The workers look up the submitting user's roles through the Hume API
security server, using the same built-in `hume.security.api-key` as Hume API and Hume Media. If you change that
key, set it on all three services (`api.env`, `media.env`, `maestro.env`).

---

## Agent

The chart registers Maestro as the Hume API agent `main`, selected by default in the Maestro panel, through the
`<fullname>-api-maestro-primary-configmap` ConfigMap (`hume-api-maestro-primary-configmap` with the default
`fullnameOverride`).

By default the agent uses the asynchronous `MAESTRO` protocol, which Deep Read and the intent selector need:

```yaml
maestro:
  agent:
    implementation: MAESTRO      # or CUSTOM, see below
    name: Maestro                # shown in the agent picker
    connectTimeoutMs: 500
    readTimeoutMs: 1000
    asyncResultTimeoutMs: 2000   # hume.maestro.async.async-result-timeout-ms on Hume API
```

`connectTimeoutMs + readTimeoutMs` must stay below `asyncResultTimeoutMs`, with room left for Hume API to wait for a
free thread; otherwise Hume API answers 504 while the call keeps holding a thread. The chart refuses to render
values that break this rule.

**Hume API older than 3.3** does not know the `MAESTRO` protocol: it would skip the agent and report that no agent
is configured. Set `maestro.agent.implementation: CUSTOM` to register the legacy synchronous agent on Maestro's
`/chat` endpoint instead.

To replace the chart's agent with your own, set `maestro.primaryConfigMapRef`; the chart then does not create its
ConfigMap. To add further agents, for example a second Maestro per LLM provider or an Orchestra webhook agent, put
their `hume.maestro.agent.*` and `hume.maestro.clients.*` properties in your own ConfigMap and reference it with:

```yaml
maestro:
  additionalConfigMapRef: 'my-extra-agents-configmap'
```

That ConfigMap is loaded after the chart's, so it can also override `hume.maestro.default.agent`.

---

## Deep Read (optional, beta)

Deep Read answers questions about the documents of a workspace. It is off by default. It needs:

- the `MAESTRO` agent (the default; the chart refuses Deep Read with `CUSTOM`),
- a Neo4j 2026.09+ database holding the Deep Read graph, filled by the ingestion workflows, and a read-only account
  for Maestro on it,
- the embedding model the ingestion workflows used. With a different model, vector search silently returns nothing.

```yaml
maestro:
  deepRead:
    enabled: true
    neo4j:
      uri: 'bolt://neo4j:7687'
      username: 'maestro_di_reader'
      database: 'deep-read'
      password:
        secretKeyName: 'deep-read-neo4j'
        secretKeyRef: 'password'
    embeddings:
      provider: azure-openai            # in-process (default), ollama or azure-openai
      model: 'text-embedding-3-large'   # Ollama model, or Azure OpenAI deployment name
  embeddings:                           # provider connections, shared by Maestro features
    azureOpenai:
      endpoint: 'https://<resource>.openai.azure.com'
      apiKey:
        secretKeyName: 'azure-embeddings'
        secretKeyRef: 'api-key'
```

For `ollama`, set `maestro.embeddings.ollama.baseUrl`; it defaults to `maestro.ollama.baseUrl`. The `in-process`
provider needs no connection and supports only `all-minilm-l6-v2`.

Maestro does not start when Deep Read is enabled with incomplete Neo4j settings, so the chart refuses to render
without the URI, username, database and password secret, or without the Azure OpenAI endpoint and key for that
provider. Further tuning (index names, limits, loops) goes through `maestro.env` as `maestro.deep-read.*` properties.

After the change, Hume API caches the intents of each agent for up to five minutes before *Deep Read* appears in
the intent selector.

---

## Debug LLM Requests

To log every LLM request and response pair for troubleshooting — **disable in production**:

```yaml
maestro:
  logLlmRequests: true
```

---

## Prometheus Metrics

```yaml
maestro:
  metrics:
    enabled: true
    serviceMonitor:
      enabled: true
      interval: 30s
      labels:
        release: kube-prometheus-stack
```

---

## Complete Example (OpenAI)

```yaml
maestro:
  enabled: true
  model:
    provider: openai
  openai:
    apiKey:
      secretKeyName: 'openai-secret'
      secretKeyRef: 'api-key'
  logLlmRequests: false
  metrics:
    enabled: true
    serviceMonitor:
      enabled: true
      labels:
        release: kube-prometheus-stack

postgresqlMaestro:
  enabled: true

api:
  remoteApi:
    enabled: true
```

---

## Verify It Works

Check that the Maestro pod is running:

```bash
kubectl get pods -n hume -l app.kubernetes.io/component=hume-maestro
```

Expected output:

```
NAME                           READY   STATUS    RESTARTS   AGE
hume-maestro-7d9c84b5f-lkp2q   1/1     Running   0          2m
```

Confirm startup:

```bash
kubectl logs -l app.kubernetes.io/component=hume-maestro -n hume | grep -i "started\|listening\|running"
```

---

## Next Steps

- [Alerting](alerting.md) — rule-based alert engine
- [Remote API / API Keys](../installation/basic-installation.md) — managing API key access
- [Monitoring](../production/monitoring.md) — Prometheus ServiceMonitor setup
