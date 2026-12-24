# fiap-mecanica-k8s-infra

Infraestrutura Kubernetes da Oficina Mecânica (Tech Challenge, Fase 4), provisionada com Terraform na AWS. É a base
dos demais repositórios: a rede e o cluster EKS são criados aqui, e os repositórios do banco e da Lambda leem seus outputs pelo state remoto.

**APIs:** [collection Postman](postman/mecanica.postman_collection.json) · [OpenAPI da Lambda](https://github.com/FIAP-Mechanics/fiap-mecanica-lambda/blob/main/openapi.yaml).

| Repositório | Papel |
|---|---|
| **fiap-mecanica-k8s-infra** (este) | VPC, cluster EKS, plataforma compartilhada (Kong, RabbitMQ, MongoDB), dashboards e alertas |
| [fiap-mecanica-infra-dbs](https://github.com/FIAP-Mechanics/fiap-mecanica-infra-dbs) | RDS PostgreSQL gerenciado |
| [fiap-mecanica-lambda](https://github.com/FIAP-Mechanics/fiap-mecanica-lambda) | Function serverless de autenticação por CPF |
| [fiap-mecanica-atendimento](https://github.com/FIAP-Mechanics/fiap-mecanica-atendimento) | Ordem de serviço e orquestração da saga (PostgreSQL) |
| [fiap-mecanica-pagamento](https://github.com/FIAP-Mechanics/fiap-mecanica-pagamento) | Orçamento, Mercado Pago e estorno (PostgreSQL) |
| [fiap-mecanica-execucao](https://github.com/FIAP-Mechanics/fiap-mecanica-execucao) | Fila, diagnóstico, reparo e estoque (MongoDB) |
| [fiap-mecanica-cadastro](https://github.com/FIAP-Mechanics/fiap-mecanica-cadastro) | Clientes, veículos, serviços, funcionários e login (PostgreSQL) |

## O que este repositório provisiona

- **Rede e cluster** (raiz): VPC com 2 AZs, subnets públicas e privadas, NAT, EKS (`aws_eks_cluster`) e node group gerenciado com
  escalabilidade (`node_min_size` / `node_max_size` por ambiente em `envs/`). No AWS Academy usa a `LabRole` existente.
- **Observabilidade** ([`observability/`](observability)): dashboard de 6 páginas (Negócio, Saga, APIs, Saúde e uptime, Kubernetes e Logs)
  e 8 condições de alerta no **New Relic**, por Terraform. Cobre latência das APIs, CPU e memória do Kubernetes, healthchecks e
  uptime, falhas no processamento de ordens de serviço e logs JSON com correlação (`request_id`, `trace.id`).
- **Plataforma** ([`platform/`](platform)): Kong, RabbitMQ, MongoDB (replica set de um nó), criação dos bancos e usuários no RDS, view da
  autenticação por CPF, secrets, Metrics Server e coletor do New Relic. Cada serviço tem usuário e banco próprios, sem acesso aos demais.
- **Scripts do laboratório** ([`scripts/`](scripts)): criação do bucket de state, secrets nos 7 repositórios, proteção de branches e
  derrubada do ambiente.

## Tecnologias

Terraform (>= 1.10, provider `aws ~> 5.80` e `newrelic ~> 3.100`), AWS (VPC, EKS, S3 para state com `use_lockfile`), New Relic, GitHub Actions.

## Diagrama da arquitetura

```mermaid
flowchart TB
    subgraph aws["AWS (us-east-1), um conjunto por ambiente"]
        subgraph vpc["VPC"]
            igw[Internet Gateway]
            subgraph pub["Subnets públicas (2 AZs)"]
                nat[NAT Gateway]
                lb[Load Balancer do Kong]
            end
            subgraph priv["Subnets privadas (2 AZs)"]
                eks["EKS<br/>node group gerenciado<br/>min/max por ambiente"]
            end
            igw --- pub
            nat --> priv
            lb --> eks
        end
        s3[("S3<br/>state: infra-k8s/ambiente.tfstate<br/>observability/ambiente.tfstate")]
    end
    gha[GitHub Actions] -- terraform apply --> aws
    gha -- terraform apply --> nr[New Relic<br/>dashboard e 8 alertas]
    eks -. "outputs: vpc_id, subnets, cluster_name, SG" .-> s3
```

## Estrutura

```
.
├── eks.tf, network.tf, ...      # VPC e EKS
├── envs/                        # homologacao.tfvars e producao.tfvars
├── observability/               # dashboard e alertas do New Relic (state próprio)
│   └── envs/
├── platform/                    # Kong, RabbitMQ, MongoDB e bootstrap do RDS (base e overlays)
├── postman/                     # collection do fluxo completo e environments
├── scripts/
│   ├── kind-local.sh            # stack completa em um cluster kind
│   ├── k8s-secrets.sh           # cria os Secrets do Kubernetes a partir do ambiente
│   ├── smoke-test.sh            # valida o gateway publicado
│   ├── aws-lab-bootstrap.sh     # bucket S3 do state (uma vez por conta)
│   ├── aws-lab-secrets.sh       # secrets/variables nos 7 repositórios
│   ├── github-governanca.sh     # proteção de main/homologacao e acesso do avaliador
│   └── aws-lab-down.sh          # destrói o ambiente (todos os repositórios)
└── .github/workflows/           # ci.yml, deploy.yml e platform.yml
```

## Stack completa em um cluster local

Com Docker, kind e kubectl, e os repositórios dos quatro serviços clonados lado a lado:

```bash
scripts/kind-local.sh
ADMIN_PASSWORD=admin123 scripts/smoke-test.sh http://localhost:8080 admin@mecanica.com
```

O gateway fica em `http://localhost:8080`, e o Mercado Pago é simulado. Para pagar pelo Postman, exponha o simulador:
`kubectl port-forward -n mecanica svc/mercadopago-simulado 8090:8090`.

## Como executar

Pré-requisitos: AWS CLI com as credenciais do Learner Lab ativas, Terraform >= 1.10 e GitHub CLI autenticado.

```bash
scripts/aws-lab-bootstrap.sh                 # imprime TF_STATE_BUCKET
terraform init \
  -backend-config="bucket=<bucket>" -backend-config="key=infra-k8s/homologacao.tfstate" \
  -backend-config="region=us-east-1" -backend-config="use_lockfile=true"
terraform apply -var-file=envs/homologacao.tfvars
```

Dashboards e alertas (precisam de `NEW_RELIC_API_KEY` e `NEW_RELIC_ACCOUNT_ID` no ambiente):

```bash
cd observability
terraform init -backend-config="bucket=<bucket>" -backend-config="key=observability/homologacao.tfstate" \
  -backend-config="region=us-east-1" -backend-config="use_lockfile=true"
terraform apply -var-file=envs/homologacao.tfvars -var="alert_email=voce@exemplo.com"
```

Validação sem credenciais: `terraform fmt -check && terraform init -backend=false && terraform validate`.

## CI/CD e deploy

- `ci.yml`: em pull request para `main` ou `homologacao`, roda `fmt -check`, `init -backend=false` e `validate` na raiz e em `observability/`.
- `deploy.yml`: um push em `homologacao` aplica o ambiente de **homologação**; um push em `main` aplica **produção** (Environment
  `producao` com aprovação). Aplica o EKS e depois `observability/` (este só se `NEW_RELIC_API_KEY` e `NEW_RELIC_ACCOUNT_ID` existirem).
- Em `Settings > Environments > homologacao` ou `producao`, configure os secrets `AWS_ACCESS_KEY_ID`,
  `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN` e a variable `TF_STATE_BUCKET`. `AWS_REGION` é opcional e usa `us-east-1` por padrão.
- Para dashboards e alertas, configure também os secrets `NEW_RELIC_API_KEY` e `NEW_RELIC_ACCOUNT_ID` e a variable `ALERT_EMAIL`.
  Cada repositório possui seus próprios Environments. O script `aws-lab-secrets.sh` pode gerar novas senhas; preserve as existentes em ambientes já implantados.

Regras do repositório: `main` e `homologacao` protegidas (sem commit direto, pull request obrigatório), configuradas por
`scripts/github-governanca.sh`. O usuário `soat-architecture` tem acesso de leitura.

### Ordem de provisionamento

1. **fiap-mecanica-k8s-infra**, workflow `Deploy`: rede e EKS.
2. **fiap-mecanica-infra-dbs**: RDS.
3. **fiap-mecanica-k8s-infra**, workflow `Plataforma`: secrets, Kong, RabbitMQ, MongoDB e bancos.
4. **fiap-mecanica-cadastro**, **execucao**, **pagamento** e **atendimento**, em qualquer ordem.
5. **fiap-mecanica-lambda**: autenticação por CPF, que lê o banco do Cadastro.

Os secrets dos serviços ficam só neste repositório (`scripts/aws-lab-secrets.sh`); os repositórios dos serviços recebem apenas as
credenciais da AWS. Para destruir: `scripts/aws-lab-down.sh <ambiente>`. O ambiente consome crédito do lab: destrua ao fim de cada sessão.

## Dockerfile

Não aplicável: este repositório contém apenas Terraform e scripts, sem imagem própria.

## Deploys ativos

| Ambiente | Cluster | Dashboard New Relic |
|---|---|---|
| Homologação | Não confirmado | Não confirmado |
| Produção | Não confirmado | Não confirmado |

Consulte os [deploys no GitHub Actions](https://github.com/FIAP-Mechanics/fiap-mecanica-k8s-infra/actions/workflows/deploy.yml).
