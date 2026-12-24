#!/usr/bin/env bash
set -euo pipefail

env=${1:?uso: aws-lab-down.sh <homologacao|producao>}
region=${AWS_REGION:-us-east-1}
account=$(aws sts get-caller-identity --query Account --output text)
bucket="mecanica-tfstate-$account"
ns=mecanica-$([ "$env" = producao ] && echo production || echo homologacao)
k8s=$(cd "$(dirname "$0")/.." && pwd)
workspace=$(dirname "$k8s")
lambda=${LAMBDA_DIR:-$workspace/fiap-mecanica-lambda}
dbs=${DBS_DIR:-$workspace/fiap-mecanica-infra-dbs}

export TF_VAR_state_bucket=$bucket TF_VAR_master_password=x TF_VAR_db_password=x TF_VAR_jwt_secret=xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx

destroy() {
  dir=$1; key=$2; shift 2
  (cd "$dir" && terraform init -input=false -reconfigure \
      -backend-config="bucket=$bucket" -backend-config="key=$key/$env.tfstate" \
      -backend-config="region=$region" -backend-config="use_lockfile=true" > /dev/null &&
    terraform destroy -auto-approve -input=false -var-file="envs/$env.tfvars" "$@")
}

if [ -n "${NEW_RELIC_API_KEY:-}" ] && [ -n "${NEW_RELIC_ACCOUNT_ID:-}" ]; then
  destroy "$k8s/observability" observability -var="alert_email=${ALERT_EMAIL:-sem-destino@example.com}" ||
    echo "Aviso: não foi possível remover os dashboards e alertas do New Relic; seguindo com a derrubada da AWS." >&2
fi

cluster=mecanica-$env
if aws eks describe-cluster --name "$cluster" --region "$region" > /dev/null 2>&1; then
  aws eks update-kubeconfig --name "$cluster" --region "$region" > /dev/null
  helm uninstall nr-k8s-otel-collector -n newrelic > /dev/null 2>&1 || true
  kubectl delete namespace newrelic --ignore-not-found --timeout=300s
  kubectl delete namespace "$ns" --ignore-not-found --timeout=300s
  # O EBS CSI apaga os volumes depois do namespace; sem a espera, eles sobrariam na conta gerando custo.
  kubectl wait --for=delete pv --all --timeout=180s ||
    echo "Aviso: há volumes não removidos; confira os volumes EBS no console da AWS." >&2
fi

destroy "$lambda/infra" auth-cpf
destroy "$dbs" infra-db
destroy "$k8s" infra-k8s

echo "Ambiente $env destruído. O bucket $bucket (state) foi mantido."
