const {test} = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const {stripTypeScriptTypes} = require("node:module");
class HttpsError extends Error {
  constructor(code, message) { super(message); this.code = code; }
}
let records, queries, disabled, requestedUid;
function snap(p) {
  return {exists: records.has(p), data: () => records.get(p), ref: {path: p}};
}
const db = {
  collection(p) {
    if (p === "academies") {
      queries.push("direct-academy");
    }
    return {doc(id) {
      const full = `${p}/${id}`;
      return {get: async () => snap(full),
        collection: (child) => db.collection(`${full}/${child}`)};
    }};
  },
  collectionGroup(name) {
    assert.equal(name, "members");
    let uid;
    return {
      where(field, op, value) {
        assert.equal(field, "userId"); assert.equal(op, "==");
        uid = value; requestedUid = uid; return this;
      },
      limit(count) { assert.equal(count, 201); return this; },
      async get() {
        const docs = [...records].filter(([p, value]) =>
          p.split("/").at(-2) === "members" && value.userId === uid)
          .slice(0, 201).map(([p]) => snap(p));
        return {docs, size: docs.length};
      },
    };
  },
};
const source = fs.readFileSync(path.join(__dirname, "../src/get_my_academies.ts"), "utf8");
const code = stripTypeScriptTypes(source).replace(/^import[\s\S]*?;\n/gm, "")
  .replace(/export (const|function) /g, "$1 ");
const {getMyAcademies, membershipAcademy} = new Function("getAuth", "getFirestore",
  "HttpsError", "onCall", code + "\nreturn {getMyAcademies, membershipAcademy};")(
  () => ({getUser: async () => ({disabled})}), () => db, HttpsError, (_, fn) => fn);
const request = {auth: {uid: "u"}, data: {uid: "victim"}};
function seed() {
  records = new Map([["users/u", {}]]); queries = []; disabled = false; requestedUid = null;
}
function link(id, status = "active", role = "student", uid = "u") {
  records.set(`academies/${id}/members/${uid}`, {userId: uid, status, roles: {[role]: true}});
  records.set(`academies/${id}`, {name: id, status: "active"});
}
test("sem login nao consulta vinculos", async () => {
  seed(); await assert.rejects(() => getMyAcademies({}), (e) => e.code === "unauthenticated");
  assert.equal(requestedUid, null);
});
test("lista apenas vinculos do token e ignora UID enviado pelo cliente", async () => {
  seed(); link("iaaf"); link("gracie-barra-neves", "active", "admin"); link("segredo", "active", "admin", "victim");
  const result = await getMyAcademies(request);
  assert.equal(requestedUid, "u");
  assert.deepEqual(result.academies.map((item) => item.id), ["gracie-barra-neves", "iaaf"]);
  assert.deepEqual(Object.keys(result.academies[0]).sort(), ["id", "name"]);
});
test("uma unidade retorna um item sem depender de catalogo fixo", async () => {
  seed(); link("academia-10000");
  assert.deepEqual((await getMyAcademies(request)).academies, [
    {id: "academia-10000", name: "academia-10000"},
  ]);
  assert(queries.length <= 4);
});
test("exclui vinculo pendente, inativo, sem perfil e unidade inativa", async () => {
  seed(); link("pending", "pending"); link("inactive", "inactive"); link("no-role");
  records.get("academies/no-role/members/u").roles = {};
  link("closed"); records.get("academies/closed").isActive = false;
  assert.deepEqual((await getMyAcademies(request)).academies, []);
});
test("compatibilidade do vinculo legado sem userId nao enumera academias", async () => {
  seed(); link("gracie-barra-neves", "active", "admin");
  delete records.get("academies/gracie-barra-neves/members/u").userId;
  assert.equal((await getMyAcademies(request)).academies[0].id, "gracie-barra-neves");
  assert.equal(requestedUid, "u");
});
test("conta bloqueada nao recebe lista e paths alheios nao concedem acesso", async () => {
  seed(); disabled = true; await assert.rejects(() => getMyAcademies(request),
    (e) => e.code === "permission-denied");
  assert.equal(membershipAcademy("other/x/members/u", "u"), null);
  assert.equal(membershipAcademy("academies/x/members/other", "u"), null);
  assert.equal(membershipAcademy("academies/x/members/u/nested/a", "u"), null);
});
test("limite de vinculos falha explicitamente sem truncar selecao", async () => {
  seed(); for (let i = 0; i < 201; i++) { link(`academy-${i}`); }
  await assert.rejects(() => getMyAcademies(request), (e) => e.code === "resource-exhausted");
});
