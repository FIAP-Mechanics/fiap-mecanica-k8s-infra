#!/usr/bin/env bash
# Sobe a stack completa em um cluster kind, com imagens construídas dos repositórios clonados lado a lado.
set -euo pipefail

cluster=${KIND_CLUSTER:-mecanica}
porta=${GATEWAY_PORT:-8080}
infra=$(cd "$(dirname "$0")/.." && pwd)
workspace=$(dirname "$infra")
servicos=(${SERVICOS:-cadastro execucao pagamento atendimento})

if ! kind get clusters 2> /dev/null | grep -qx "$cluster"; then
  kind create cluster --name "$cluster" --config - <<YAML
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
  - role: control-plane
    extraPortMappings:
      - { containerPort: 30080, hostPort: $porta }
YAML
fi
kubectl config use-context "kind-$cluster" > /dev/null

for s in "${servicos[@]}"; do
  docker build -q -t "mecanica/$s:fase4" "$workspace/fiap-mecanica-$s"
  kind load docker-image "mecanica/$s:fase4" --name "$cluster"
done

export JWT_SECRET=${JWT_SECRET:-0123456789abcdef0123456789abcdef} ADMIN_PASSWORD=${ADMIN_PASSWORD:-admin123}
export MERCADOPAGO_ACCESS_TOKEN=${MERCADOPAGO_ACCESS_TOKEN:-local} MERCADOPAGO_WEBHOOK_SECRET=${MERCADOPAGO_WEBHOOK_SECRET:-local}
for nome in DATABASE AUTH_CPF_DB CADASTRO_DB PAGAMENTO_DB ATENDIMENTO_DB MONGODB_ROOT MONGODB_EXECUCAO RABBITMQ; do
  export "${nome}_PASSWORD=local-$(echo "$nome" | tr 'A-Z_' 'a-z-')"
done
export MONGODB_REPLICA_KEY=chaveLocalDoReplicaSet
"$infra/scripts/k8s-secrets.sh" mecanica

kubectl apply -k "$infra/platform/addons/metrics-server/overlays/local"
kubectl apply -k "$infra/platform/overlays/local"
kubectl wait -n mecanica --for=condition=complete job/rds-bootstrap job/mongodb-init --timeout=300s
for s in "${servicos[@]}"; do
  kubectl apply -k "$workspace/fiap-mecanica-$s/k8s/overlays/local"
done
for s in rabbitmq mongodb; do kubectl rollout status "statefulset/$s" -n mecanica --timeout=300s; done
for s in "${servicos[@]}" kong auth-cpf; do kubectl rollout status "deployment/$s" -n mecanica --timeout=300s; done
kubectl wait -n mecanica --for=condition=complete job/auth-cpf-db-init --timeout=300s

echo "Gateway: http://localhost:$porta"
echo "Remova com: kind delete cluster --name $cluster"
