-- No RDS o administrador não é superusuário: precisa ser membro do papel para criar um banco que pertence a ele.
SELECT 'mecanica_' || :'servico' AS nome \gset

SELECT format('CREATE ROLE %I LOGIN', :'nome')
WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = :'nome') \gexec

ALTER ROLE :"nome" PASSWORD :'senha';
GRANT :"nome" TO CURRENT_USER;

SELECT format('CREATE DATABASE %I OWNER %I', :'nome', :'nome')
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = :'nome') \gexec

REVOKE ALL ON DATABASE :"nome" FROM PUBLIC;
