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

## Ask the Docs (optional)

Ask the Docs answers questions about Hume itself. A general-purpose LLM knows nothing about Hume, so Maestro grounds
its answers in a graph of the Hume User Guide that GraphAware publishes with each Hume release. It is off by default.
It needs:

- a Neo4j 2026.09+ instance that Maestro can reach (the chart does not deploy one),
- the documentation graph for your Hume version, loaded into a database behind the `documentation.ai` alias,
- a read-only account for Maestro on it.

No embedding settings are needed: Ask the Docs uses the embedding model bundled in Maestro.

> **Ask the Docs always appears in the intent selector.** Maestro offers it whether or not it is configured. Without
> this configuration, every Ask the Docs question fails.

### Prepare Neo4j

Create a read-only role and the service account Maestro uses:

```cypher
CREATE ROLE docs_reader IF NOT EXISTS;
CREATE USER maestro_service_account IF NOT EXISTS SET PASSWORD '<password>' CHANGE NOT REQUIRED;
GRANT ROLE docs_reader TO maestro_service_account;
```

Load the documentation graph for your Hume version. Neo4j can seed the database straight from the published backup,
if the instance is allowed to read from `https` seed URIs:

```cypher
CREATE DATABASE `docs.ai-3.3.0`
OPTIONS { existingData: 'use', seedURI: 'https://downloads.graphaware.com/neo4j-databases/docs.ai-3.3.0.backup' }
WAIT;
```

Without internet access from Neo4j, download the same file and restore it:

```bash
bin/neo4j-admin database restore --from-path=/path/to/backups/docs.ai-3.3.0.backup docs.ai-3.3.0
```

Grant the role read access, and point the alias at the database:

```cypher
GRANT ACCESS ON DATABASE `docs.ai-3.3.0` TO docs_reader;
GRANT MATCH {*} ON GRAPH `docs.ai-3.3.0` TO docs_reader;
CREATE OR REPLACE ALIAS `documentation.ai` FOR DATABASE `docs.ai-3.3.0`;
```

### Configure the chart

```yaml
maestro:
  askTheDocs:
    enabled: true
    neo4j:
      uri: 'bolt://neo4j:7687'
      username: 'maestro_service_account'
      database: 'documentation.ai'     # the default
      password:
        secretKeyName: 'docs-neo4j'
        secretKeyRef: 'password'
```

The chart refuses to render Ask the Docs without the URI, username, database and password secret. Connection
tuning (timeouts, pool size) goes through `maestro.env` as `maestro.askthedocs.neo4j.*` properties.

Answers depend on the user's role. With Keycloak, Maestro reads the roles from the `keycloak.client` client, which
the chart already sets; users with `ROLE_ADMINISTRATOR` get the data engineer documentation, everyone else the analyst
documentation. To read the roles from another client, set `maestro.user-type.resource-access-key` in `maestro.env`.

Maestro connects to Neo4j once, at startup. If the database cannot be reached then, Ask the Docs stays unavailable
until the Maestro pod restarts: `Failed to connect to Neo4j` or `SectionRetriever initialized without Neo4j
connectivity` in the Maestro logs.

### On each Hume upgrade

The chart needs no change. Load the `docs.ai-<new version>` database as above, grant the role access to it, and run
`CREATE OR REPLACE ALIAS` to repoint `documentation.ai`. Maestro picks up the new graph on its next query. The old
database can then be dropped.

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
