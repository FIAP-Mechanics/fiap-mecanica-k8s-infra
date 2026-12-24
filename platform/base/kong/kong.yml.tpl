_format_version: "3.0"
_transform: true

# Template: __JWT_ISSUER__, __JWT_SECRET__ e __CORS_ORIGIN__ são substituídos pelo initContainer do Deployment
# a partir de JWT_ISSUER (ConfigMap common-config), JWT_SECRET (Secret mecanica-shared-secrets) e CORS_ORIGIN.
# Dados de pessoas exigem JWT em todos os métodos; em veículos, serviços e estoque, GET é público e escrita exige JWT.
# Regex usam regex_priority: rotas mais específicas vencem a rota protegida do mesmo prefixo (0).
# __LAMBDA_*__ configuram o plugin aws-lambda de /auth/cpf (RIE local ou AWS Lambda real).

consumers:
  - username: mecanica-servicos
    jwt_secrets:
      - key: "__JWT_ISSUER__"
        algorithm: HS256
        secret: "__JWT_SECRET__"

plugins:
  - name: correlation-id
    config:
      header_name: X-Request-ID
      generator: uuid
      echo_downstream: true
  - name: cors
    config:
      origins: ["__CORS_ORIGIN__"]
      methods: [GET, POST, PUT, PATCH, DELETE, OPTIONS]
      headers: [Authorization, Content-Type, X-Request-ID]
      exposed_headers: [X-Request-ID]
      max_age: 3600
  - name: rate-limiting
    config:
      minute: 600
      policy: local
      limit_by: ip
  - name: opentelemetry
    enabled: __OTEL_ENABLED__
    config:
      traces_endpoint: "__OTEL_TRACES_ENDPOINT__"
      sampling_rate: 1
      headers:
        api-key: "__OTEL_API_KEY__"
      resource_attributes:
        service.name: kong-gateway
        deployment.environment: "__DEPLOYMENT_ENVIRONMENT__"

services:
  - name: cadastro
    url: http://cadastro:8081
    routes:
      - name: cadastro-login
        paths: [/auth/login]
        methods: [POST, OPTIONS]
        strip_path: false
      - name: cadastro-protegido
        paths: [/cliente, /funcionarios]
        strip_path: false
        plugins:
          - name: jwt
            config:
              key_claim_name: iss
              claims_to_verify: [exp]
              run_on_preflight: false
      - name: veiculo-leitura
        paths: [/veiculos]
        methods: [GET, HEAD, OPTIONS]
        strip_path: false
      - name: veiculo-escrita
        paths: [/veiculos]
        strip_path: false
        plugins:
          - name: jwt
            config:
              key_claim_name: iss
              claims_to_verify: [exp]
              run_on_preflight: false
      - name: servico-leitura
        paths: [/servicos]
        methods: [GET, HEAD, OPTIONS]
        strip_path: false
      - name: servico-escrita
        paths: [/servicos]
        strip_path: false
        plugins:
          - name: jwt
            config:
              key_claim_name: iss
              claims_to_verify: [exp]
              run_on_preflight: false

  - name: execucao
    url: http://execucao:8083
    routes:
      - name: execucao-protegido
        paths: [/execucoes]
        strip_path: false
        plugins:
          - name: jwt
            config:
              key_claim_name: iss
              claims_to_verify: [exp]
              run_on_preflight: false
      - name: estoque-leitura
        paths: [/estoque]
        methods: [GET, HEAD, OPTIONS]
        strip_path: false
      - name: estoque-escrita
        paths: [/estoque]
        strip_path: false
        plugins:
          - name: jwt
            config:
              key_claim_name: iss
              claims_to_verify: [exp]
              run_on_preflight: false

  # O webhook é público: o serviço valida a assinatura e confirma o pagamento na API do Mercado Pago.
  - name: pagamento
    url: http://pagamento:8082
    routes:
      - name: pagamento-webhook
        paths: [/pagamentos/webhook]
        methods: [POST, OPTIONS]
        strip_path: false
      - name: pagamento-protegido
        paths: [/orcamentos]
        strip_path: false
        plugins:
          - name: jwt
            config:
              key_claim_name: iss
              claims_to_verify: [exp]
              run_on_preflight: false

  - name: atendimento
    url: http://atendimento:8086
    routes:
      - name: atendimento-protegido
        paths: [/atendimento, /templates]
        strip_path: false
        plugins:
          - name: jwt
            config:
              key_claim_name: iss
              claims_to_verify: [exp]
              run_on_preflight: false

  - name: auth-cpf
    url: http://localhost:8000
    routes:
      - name: auth-cpf-login
        paths: [/auth/cpf]
        methods: [POST, OPTIONS]
        strip_path: false
        plugins:
          - name: rate-limiting
            config:
              minute: 20
              policy: local
              limit_by: ip
          - name: aws-lambda
            config:
              host: "__LAMBDA_HOST__"
              port: __LAMBDA_PORT__
              disable_https: __LAMBDA_DISABLE_HTTPS__
              aws_region: "__LAMBDA_REGION__"
              function_name: "__LAMBDA_FUNCTION__"
              aws_key: "__LAMBDA_AWS_KEY__"
              aws_secret: "__LAMBDA_AWS_SECRET__"
              awsgateway_compatible: true
              forward_request_body: true
              forward_request_headers: true
              is_proxy_integration: true
