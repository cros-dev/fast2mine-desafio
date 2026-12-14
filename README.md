# Healthchecks no GKE

Deploy do Healthchecks (`v5.0.3`) no GKE via Terraform, com Prometheus, Grafana, Loki, OpenTelemetry e SigNoz.

## Aplicação e motivo da escolha

Em 2024 eu mantinha um GLPI em VM e agendei um `cron` para compactar `/var/www/` com `tar` e mover o backup para outro diretório. O problema é que o `cron` rodava em silêncio: se falhasse ou travasse, eu só ia descobrir na hora de restaurar.

O Healthchecks resolve isso. Os scripts mandam um ping HTTP no início e no fim da rotina; se passar do prazo ou der erro, ele registra o histórico e avisa. Além disso, como usa Python/Django com PostgreSQL, deu para instrumentar traces reais com OpenTelemetry até o banco.

## Arquitetura

O código está dividido em quatro pastas:

- `app/`: `Dockerfile` com `healthchecks:v5.0.3` + pacotes do OpenTelemetry, `entrypoint.sh` e `docker-compose.yml` que usei para validar a aplicação e os traces localmente antes de subir na nuvem.
- `terraform/`: criação da VPC, sub-rede em São Paulo (`southamerica-east1`), Cloud NAT, Artifact Registry e cluster GKE (`healthchecks-gke`).
- `k8s/`: namespaces `healthchecks-prod` e `observability`, PostgreSQL (`StatefulSet` com disco de 5Gi e `postgres-exporter`), Deployment do Healthchecks (`LoadBalancer`) e `NetworkPolicy`.
- `observability/`: configurações Helm do Prometheus/Grafana (`kube-prometheus-stack`), Loki, Promtail e SigNoz, mais o OTel Collector central, `ServiceMonitors` e regras de alerta.

Fluxo básico:
- A aplicação roda no namespace `healthchecks-prod`, falando com o Postgres na porta `5432` e enviando OTLP na porta `4317` para o `otel-collector` no namespace `observability`.
- O `otel-collector` repassa os traces para o SigNoz (ClickHouse) e expõe métricas na porta `8889` para o Prometheus.
- O Promtail coleta os logs dos containers nos nós e envia para o Loki, ligado no Grafana junto com o Prometheus.

## Decisões técnicas

- Subi a infra por Terraform em `southamerica-east1-a` com dois nós `e2-standard-2` para ter memória suficiente para toda a observabilidade sem custo de multi-zona no teste, além de facilitar destruir tudo depois.
- Deixei o PostgreSQL dentro do cluster em `StatefulSet` com PVC em vez de usar Cloud SQL gerenciado para manter o custo baixo e tudo portável no Kubernetes.
- Coloquei o OTel Collector no meio para a aplicação não falar direto com o SigNoz nem ficar presa a um único destino.
- Usei Loki em modo `SingleBinary` com Promtail no lugar de Elasticsearch para consumir bem menos memória e disco.

## O que foi monitorado

- Saúde HTTP (`/api/v3/status/`), requisições Django e queries SQL no PostgreSQL via OpenTelemetry e SigNoz.
- Status do banco (`pg_up`), conexões ativas e uso do volume pelo `postgres-exporter` no Prometheus.
- CPU, memória e reinícios dos nós e pods pelo `kube-prometheus-stack`.
- Logs dos namespaces `healthchecks-prod` e `observability` no Loki pelo Grafana.
- Alertas em `observability/02-monitors-alerts.yaml` para queda da aplicação (`HealthchecksPodDown`), queda do banco (`PostgresDown`), reinícios excessivos e disco acima de 80%.

## Segurança

- A imagem usa tag fixa (`v5.0.3`) e roda sem root (`USER hc`, `uid=999`, sem escalação de privilégio).
- `.env`, `*secret*.yaml` e estado do Terraform ficam fora do Git via `.gitignore`; as senhas entram no cluster por `Kubernetes Secrets` (modelo em `k8s/01-secrets.example.yml`).
- Os nós do GKE são privados (sem IP público, saindo pelo Cloud NAT) e usam uma Service Account própria só com permissão de leitura no Registry e escrita de logs e métricas.
- A `NetworkPolicy` no Dataplane V2 libera a porta `5432` do Postgres só para o pod do Healthchecks e a `9187` só para o namespace `observability`.
- Prometheus, Grafana, Loki e SigNoz ficam apenas internos (`ClusterIP`), acessados só por `port-forward`, e o Healthchecks restringe o `ALLOWED_HOSTS`.

## Como subir

1. Subir infra no GCP (`cd terraform && terraform init && terraform apply`).
2. Pegar credenciais do cluster (`gcloud container clusters get-credentials healthchecks-gke --zone southamerica-east1-a --project fast2mine-desafio-517714`).
3. Buildar e enviar a imagem de `app/` para o Artifact Registry.
4. Copiar `k8s/01-secrets.example.yml` para `k8s/01-secrets.yaml`, preencher as senhas e aplicar `k8s/`.
5. Instalar os releases Helm de `observability/` (`kube-prometheus-stack`, `loki`, `promtail` e `signoz`) e aplicar `01-otel-collector.yaml` e `02-monitors-alerts.yaml`.

Para abrir os painéis internos localmente (mantenha os túneis abertos no terminal e acesse via `localhost`):

```bash
# 1. Pegar a senha do usuário admin do Grafana
kubectl get secret -n observability monitoring-grafana -o jsonpath="{.data.admin-password}" | base64 -d ; echo

# 2. Abrir túnel do Grafana -> http://localhost:3000
kubectl port-forward -n observability svc/monitoring-grafana 3000:80

# 3. Abrir túnel do SigNoz (em outro terminal) -> http://localhost:8080
kubectl port-forward -n observability svc/signoz 8080:8080
```
