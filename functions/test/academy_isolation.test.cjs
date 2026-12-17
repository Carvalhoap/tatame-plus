const {test} = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const {stripTypeScriptTypes} = require("node:module");
const {createHash, randomBytes} = require("node:crypto");
class HttpsError extends Error {
  constructor(code, message) { super(message); this.code = code; }
}
class Timestamp {
  static fromMillis(value) { return new Timestamp(value); }
  constructor(millis) { this.millis = millis; }
  toMillis() { return this.millis; }
}
const FieldValue = {
  serverTimestamp: () => "SERVER_TIME",
  arrayUnion: (...values) => ({unionValues: values}),
};
let docs, accounts, authWrites, writes, serial, consumeDuringTransaction;
const roles = {admin: false, partner: false, teacher: false, student: false, guardian: false};
const getPath = (academy, suffix) => `academies/${academy}/${suffix}`;
const snap = (p) => ({exists: docs.has(p), id: p.split("/").at(-1),
  data: () => docs.get(p), ref: reference(p)});
function reference(p) {
  return {path: p, collection: (name) => collection(`${p}/${name}`),
    get: async () => snap(p),
    set: async (value) => apply({kind: "set", ref: {path: p}, value})};
}
function collection(p) {
  return {doc: (id = `generated_${++serial}`) => reference(`${p}/${id}`),
    get: async () => ({docs: [...docs.keys()].filter((key) =>
      key.startsWith(p + "/") && !key.slice(p.length + 1).includes("/"))
      .map(snap)})};
}
function apply(write) {
  const p = write.ref.path;
  if (write.kind === "create" && docs.has(p)) {
    throw new Error("Already exists");
  }
  const result = {...(docs.get(p) ?? {}), ...write.value};
  for (const [key, value] of Object.entries(write.value)) {
    if (value && value.unionValues) {
      result[key] = [...new Set([...(docs.get(p)?.[key] ?? []), ...value.unionValues])];
    }
  }
  docs.set(p, result); writes.push(write);
}
function batch() {
  const pending = [];
  return {
    create: (ref, value) => pending.push({kind: "create", ref, value}),
    update: (ref, value) => pending.push({kind: "update", ref, value}),
    set: (ref, value) => pending.push({kind: "set", ref, value}),
    async commit() { pending.forEach(apply); },
    pending,
  };
}
const db = {collection, batch,
  collectionGroup() {
    let uid;
    return {where(key, op, value) { uid = value; return this; },
      limit() { return this; },
      async get() {
        const records = [...docs.keys()].filter((p) =>
          p.split("/")[2] === "members" && docs.get(p).userId === uid).map(snap);
        return {size: records.length, docs: records};
      }};
  },
  async runTransaction(callback) {
    if (consumeDuringTransaction) {
      const p = consumeDuringTransaction;
      docs.set(p, {...docs.get(p), status: "used"});
      consumeDuringTransaction = null;
    }
    const b = batch();
    await callback({...b, get: async (ref) => snap(ref.path)});
    await b.commit();
  },
};
const auth = {
  async createUser(data) {
    if ([...accounts.values()].some((account) => account.email === data.email)) {
      throw Object.assign(new Error("Existing email"), {code: "auth/email-already-exists"});
    }
    authWrites.push({kind: "create", ...data});
    const user = {uid: "new_user", ...data}; accounts.set(user.uid, user); return user;
  },
  async getUser(uid) { return accounts.get(uid); },
  async updateUser(uid, value) {
    authWrites.push({kind: "update", uid, ...value});
    accounts.set(uid, {...accounts.get(uid), ...value});
  },
  async deleteUser(uid) { authWrites.push({kind: "delete", uid}); accounts.delete(uid); },
};
function load(file, exports) {
  const source = fs.readFileSync(path.join(__dirname, "../src/", file), "utf8");
  const code = stripTypeScriptTypes(source).replace(/^import[\s\S]*?;\n/gm, "")
    .replace(/export const /g, "const ");
  return new Function("createHash", "randomBytes", "getAuth", "getFirestore", "FieldValue", "Timestamp",
    "logger", "HttpsError", "onCall", code + `\nreturn {${exports}};`)(
    createHash, randomBytes, () => auth, () => db, FieldValue, Timestamp,
    {info() {}, error() {}}, HttpsError, (_, handler) => handler);
}
const {selfRegisterUser} = load("self_register_user.ts", "selfRegisterUser");
const {updateAcademyUser} = load("update_academy_user.ts", "updateAcademyUser");
const {syncAcademyMemberProfiles} = load("create_academy_user.ts", "syncAcademyMemberProfiles");
const code = "1234567890ABCDEF12345678";
const codeFor = (academy) => academy === "iaaf" ? "ABCDEF1234567890ABCDEF12" : code;
const hashFor = (academy) => createHash("sha256").update(codeFor(academy)).digest("hex");
const invite = (academy) => getPath(academy, `registrationInvites/${hashFor(academy)}`);
function seed() {
  docs = new Map(); accounts = new Map(); authWrites = []; writes = []; serial = 0;
  consumeDuringTransaction = null;
  accounts.set("rafael", {uid: "rafael", email: "r@example.com", disabled: false});
  docs.set("users/rafael", {displayName: "Nome global", email: "r@example.com",
    isActive: true, academyIds: ["gracie-barra-neves"]});
  docs.set(getPath("gracie-barra-neves", "members/rafael"), {
    userId: "rafael", displayName: "Nome GB", status: "active", isActive: true,
    roles: {...roles, admin: true, teacher: true}});
  for (const academy of ["gracie-barra-neves", "iaaf"]) {
    docs.set(getPath(academy, "members/manager"), {userId: "manager", status: "active",
      roles: {...roles, admin: true}});
    docs.set("users/manager", {displayName: "Gestor", isActive: true});
    docs.set(invite(academy), {academyId: academy, status: "available",
      expiresAt: new Timestamp(Date.now() + 100000)});
  }
}
function registration(academy, existing = false) {
  return {auth: existing ? {uid: "rafael"} : undefined,
    data: {academyId: academy, invitationCode: codeFor(academy), displayName: "Nome IAAF",
      email: existing ? "r@example.com" : "new@example.com", password: "senha-segura",
      phone: "21999999999", roles: ["admin"]}};
}
function update(academy, active) {
  return {auth: {uid: "manager"}, data: {academyId: academy, userId: "rafael",
    displayName: "Nome local", roles: ["student"], isActive: active}};
}
test("novo cadastro fica pendente e vinculado exclusivamente a academia escolhida", async () => {
  seed(); await selfRegisterUser(registration("iaaf"));
  assert.equal(docs.get("users/new_user").academyId, "iaaf");
  const member = docs.get(getPath("iaaf", "members/new_user"));
  assert.equal(member.status, "pending");
  assert.equal(member.roles.admin, false);
  assert(!docs.has(getPath("gracie-barra-neves", "members/new_user")));
});
test("convite de uma unidade nao permite cadastro na outra", async () => {
  seed(); docs.delete(invite("iaaf"));
  await assert.rejects(() => selfRegisterUser(registration("iaaf")),
    (error) => error.code === "failed-precondition");
  assert.equal(authWrites.length, 0); assert.equal(writes.length, 0);
});
test("cadastro legado sem academyId continua restrito a GB", async () => {
  seed(); const request = registration("gracie-barra-neves"); delete request.data.academyId;
  await selfRegisterUser(request);
  assert(docs.has(getPath("gracie-barra-neves", "members/new_user")));
  assert(!docs.has(getPath("iaaf", "members/new_user")));
});
test("mesma conta solicita outro vinculo sem alterar GB, senha ou perfil global", async () => {
  seed(); const before = {...docs.get(getPath("gracie-barra-neves", "members/rafael"))};
  await selfRegisterUser(registration("iaaf", true));
  assert.deepEqual(docs.get(getPath("gracie-barra-neves", "members/rafael")), before);
  assert.equal(docs.get("users/rafael").displayName, "Nome global");
  assert.equal(docs.get("users/rafael").isActive, true);
  assert.equal(docs.get(getPath("iaaf", "members/rafael")).status, "pending");
  assert.deepEqual(docs.get("users/rafael").academyIds, ["gracie-barra-neves", "iaaf"]);
  assert.equal(authWrites.length, 0);
});
test("email existente sem autenticacao nao recebe novo vinculo", async () => {
  seed(); const request = registration("iaaf"); request.data.email = "r@example.com";
  await assert.rejects(() => selfRegisterUser(request));
  assert(!docs.has(getPath("iaaf", "members/rafael")));
  assert(accounts.has("rafael")); assert.equal(writes.length, 0);
});
test("token de outra identidade e academia invalida sao rejeitados", async () => {
  seed(); const request = registration("iaaf", true); request.data.email = "outro@example.com";
  await assert.rejects(() => selfRegisterUser(request), (e) => e.code === "permission-denied");
  await assert.rejects(() => selfRegisterUser(registration("invalida")));
  assert.equal(authWrites.length, 0); assert.equal(writes.length, 0);
});
test("vinculo existente nunca e sobrescrito nem conta existente removida", async () => {
  seed(); await assert.rejects(() => selfRegisterUser(registration("gracie-barra-neves", true)),
    (e) => e.code === "already-exists");
  assert.equal(docs.get(getPath("gracie-barra-neves", "members/rafael")).roles.admin, true);
  assert.equal(authWrites.length, 0);
});
test("convite consumido durante transacao impede vinculo e reverte apenas Auth novo", async () => {
  seed(); consumeDuringTransaction = invite("iaaf");
  await assert.rejects(() => selfRegisterUser(registration("iaaf")));
  assert(authWrites.some((write) => write.kind === "delete" && write.uid === "new_user"));
  assert(!docs.has("users/new_user")); assert(accounts.has("rafael"));
});
test("desativacao local preserva acesso global e vinculo da outra academia", async () => {
  seed(); docs.set(getPath("iaaf", "members/rafael"), {userId: "rafael", status: "active",
    roles: {...roles, admin: true}, isActive: true});
  await updateAcademyUser(update("iaaf", false));
  assert.equal(docs.get(getPath("iaaf", "members/rafael")).status, "inactive");
  assert.equal(docs.get(getPath("gracie-barra-neves", "members/rafael")).status, "active");
  assert.equal(docs.get("users/rafael").isActive, true);
  assert.equal(docs.get("users/rafael").displayName, "Nome global");
  assert.equal(accounts.get("rafael").disabled, false); assert.equal(authWrites.length, 0);
});
test("gestor de outra unidade nao pode editar nem ativar vinculo", async () => {
  seed(); docs.delete(getPath("iaaf", "members/manager"));
  await assert.rejects(() => updateAcademyUser(update("iaaf", true)),
    (e) => e.code === "permission-denied");
  assert.equal(authWrites.length, 0); assert.equal(writes.length, 0);
});
test("sincronizacao conserva nome local e situacao local", async () => {
  seed(); docs.set(getPath("iaaf", "members/rafael"), {userId: "rafael", status: "inactive",
    displayName: "Nome exclusivo IAAF", roles, isActive: false});
  await syncAcademyMemberProfiles({auth: {uid: "manager"}, data: {academyId: "iaaf"}});
  const member = docs.get(getPath("iaaf", "members/rafael"));
  assert.equal(member.displayName, "Nome exclusivo IAAF"); assert.equal(member.isActive, false);
  assert.equal(member.status, "inactive");
});
test("reativacao de conta legada unica e suportada", async () => {
  seed(); docs.delete(getPath("gracie-barra-neves", "members/rafael"));
  docs.set(getPath("iaaf", "members/rafael"), {userId: "rafael", status: "inactive", roles});
  docs.set("users/rafael", {isActive: false}); accounts.get("rafael").disabled = true;
  await updateAcademyUser(update("iaaf", true));
  assert.equal(accounts.get("rafael").disabled, false);
});
test("gestor local nao remove bloqueio global de uma conta compartilhada", async () => {
  seed(); docs.set(getPath("iaaf", "members/rafael"), {userId: "rafael", status: "inactive", roles});
  accounts.get("rafael").disabled = true;
  await assert.rejects(() => updateAcademyUser(update("iaaf", true)),
    (e) => e.code === "failed-precondition");
  assert.equal(accounts.get("rafael").disabled, true);
  assert.equal(writes.length, 0); assert.equal(authWrites.length, 0);
});

test("convite determina unidade sem academyId enviado pelo aplicativo", async () => {
  seed(); const request = registration("iaaf"); delete request.data.academyId;
  await selfRegisterUser(request);
  assert.equal(docs.get("users/new_user").academyId, "iaaf");
});
test("indice privado permite convite para academia futura sem catalogo fixo", async () => {
  seed(); const academy = "academia-10000";
  const request = registration("iaaf"); delete request.data.academyId;
  const hash = hashFor("iaaf");
  docs.set("registrationInviteLookup/" + hash, {academyId: academy});
  docs.set(getPath(academy, `registrationInvites/${hash}`), {
    academyId: academy, status: "available", expiresAt: new Timestamp(Date.now() + 100000),
  });
  await selfRegisterUser(request);
  assert.equal(docs.get("users/new_user").academyId, academy);
});
test("academia enviada manualmente nao muda destino do convite", async () => {
  seed(); const request = registration("iaaf");
  request.data.academyId = "gracie-barra-neves";
  await assert.rejects(() => selfRegisterUser(request),
    (error) => error.code === "failed-precondition");
  assert.equal(writes.length, 0);
});

test("convite novo grava roteamento privado e permite cadastro sem escolher unidade", async () => {
  seed();
  docs.set(getPath("academia-futura", "members/manager"), {
    status: "active", roles: {...roles, admin: true},
  });
  const {createRegistrationInvite} = load("create_registration_invite.ts", "createRegistrationInvite");
  const result = await createRegistrationInvite({auth: {uid: "manager"},
    data: {academyId: "academia-futura"}});
  const hash = createHash("sha256").update(result.code.replace(/-/g, "")).digest("hex");
  assert.equal(docs.get("registrationInviteLookup/" + hash).academyId, "academia-futura");
  const request = registration("iaaf");
  delete request.data.academyId;
  request.data.invitationCode = result.code;
  await selfRegisterUser(request);
  assert.equal(docs.get("users/new_user").academyId, "academia-futura");
});
