#!/usr/bin/env bash
set -euo pipefail

ns=${1:?uso: k8s-secrets.sh <namespace>, com as senhas no ambiente}
kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f - > /dev/null

NS=$ns python3 - <<'PY' | kubectl apply -f -
import json
import os
import sys

obrigatorias = ['JWT_SECRET', 'ADMIN_PASSWORD', 'DATABASE_PASSWORD', 'AUTH_CPF_DB_PASSWORD', 'CADASTRO_DB_PASSWORD',
                'PAGAMENTO_DB_PASSWORD', 'ATENDIMENTO_DB_PASSWORD', 'MONGODB_ROOT_PASSWORD', 'MONGODB_REPLICA_KEY',
                'MONGODB_EXECUCAO_PASSWORD', 'RABBITMQ_PASSWORD', 'MERCADOPAGO_ACCESS_TOKEN', 'MERCADOPAGO_WEBHOOK_SECRET']
faltando = [nome for nome in obrigatorias if not os.environ.get(nome)]
if faltando:
    sys.exit('Defina no ambiente: ' + ', '.join(faltando))

e = os.environ
email = {'MAIL_USERNAME': e.get('MAIL_USERNAME') or 'skip', 'MAIL_PASSWORD': e.get('MAIL_PASSWORD') or 'skip'}


def postgres(servico):
    return {'SPRING_DATASOURCE_USERNAME': f'mecanica_{servico}',
            'SPRING_DATASOURCE_PASSWORD': e[f'{servico.upper()}_DB_PASSWORD']}


mongodb_uri = (f"mongodb://mecanica_execucao:{e['MONGODB_EXECUCAO_PASSWORD']}@mongodb:27017/mecanica_execucao"
               '?replicaSet=rs0&authSource=mecanica_execucao')
secrets = {
    'mecanica-shared-secrets': {'JWT_SECRET': e['JWT_SECRET']},
    'rabbitmq-secrets': {'RABBITMQ_USERNAME': 'mecanica', 'RABBITMQ_PASSWORD': e['RABBITMQ_PASSWORD']},
    'postgres-admin': {'PGUSER': 'mecanica', 'PGPASSWORD': e['DATABASE_PASSWORD']},
    'mongodb-secrets': {'MONGODB_ROOT_USERNAME': 'root', 'MONGODB_ROOT_PASSWORD': e['MONGODB_ROOT_PASSWORD'],
                        'MONGODB_REPLICA_KEY': e['MONGODB_REPLICA_KEY'],
                        'MONGODB_EXECUCAO_PASSWORD': e['MONGODB_EXECUCAO_PASSWORD']},
    'auth-cpf-secrets': {'AUTH_CPF_DB_PASSWORD': e['AUTH_CPF_DB_PASSWORD']},
    'newrelic-secrets': {'NEW_RELIC_LICENSE_KEY': e.get('NEW_RELIC_LICENSE_KEY', '')},
    'cadastro-secrets': {**postgres('cadastro'), 'ADMIN_EMAIL': e.get('ADMIN_EMAIL') or 'admin@mecanica.com',
                         'ADMIN_PASSWORD': e['ADMIN_PASSWORD']},
    'pagamento-secrets': {**postgres('pagamento'), **email, 'MERCADOPAGO_ACCESS_TOKEN': e['MERCADOPAGO_ACCESS_TOKEN'],
                          'MERCADOPAGO_WEBHOOK_SECRET': e['MERCADOPAGO_WEBHOOK_SECRET']},
    'atendimento-secrets': {**postgres('atendimento'), **email},
    'execucao-secrets': {'MONGODB_URI': mongodb_uri},
}
itens = [{'apiVersion': 'v1', 'kind': 'Secret', 'metadata': {'name': nome, 'namespace': e['NS']},
          'type': 'Opaque', 'stringData': dados} for nome, dados in secrets.items()]
print(json.dumps({'apiVersion': 'v1', 'kind': 'List', 'items': itens}))
PY
