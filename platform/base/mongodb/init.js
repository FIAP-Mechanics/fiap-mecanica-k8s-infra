const usuario = encodeURIComponent(process.env.MONGODB_ROOT_USERNAME);
const senha = encodeURIComponent(process.env.MONGODB_ROOT_PASSWORD);
const conexao = connect(`mongodb://${usuario}:${senha}@mongodb:27017/admin?directConnection=true`);

try {
  conexao.adminCommand({ replSetInitiate: { _id: "rs0", members: [{ _id: 0, host: "mongodb:27017" }] } });
} catch (erro) {
  if (erro.codeName !== "AlreadyInitialized") throw erro;
}

while (!conexao.hello().isWritablePrimary) sleep(500);

const banco = conexao.getSiblingDB("mecanica_execucao");
const acesso = {
  pwd: process.env.MONGODB_EXECUCAO_PASSWORD,
  roles: [{ role: "readWrite", db: "mecanica_execucao" }],
};
if (banco.getUser("mecanica_execucao")) {
  banco.updateUser("mecanica_execucao", acesso);
} else {
  banco.createUser({ user: "mecanica_execucao", ...acesso });
}
print("Replica set e usuário do MongoDB prontos");
