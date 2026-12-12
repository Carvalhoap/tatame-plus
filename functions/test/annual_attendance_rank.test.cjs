const assert = require("node:assert/strict");
const {test} = require("node:test");
const {
  attendanceYear, yearStart, buildAnnualPositions, rankAccess,
} = require("../lib/annual_attendance_rank_logic.js");
const start = +yearStart(2026);
const end = +yearStart(2027);
const entry = (studentId, isValid = true, milliseconds = start) => ({
  studentId, isValid, milliseconds,
});
test("ano segue meia-noite de Sao Paulo, sem apagar historico", () => {
  assert.equal(attendanceYear(new Date("2027-01-01T02:59:59Z")), 2026);
  assert.equal(attendanceYear(new Date("2027-01-01T03:00:00Z")), 2027);
  assert.equal(yearStart(2027).toISOString(), "2027-01-01T03:00:00.000Z");
});
test("classificacao geral e empates 1, 1, 3", () => {
  const result = buildAnnualPositions(["a", "b", "c"], [
    entry("a"), entry("b"), entry("a"), entry("b"), entry("c"),
  ], start, end);
  assert.deepEqual({...result}, {a: 1, b: 1, c: 3});
});
test("invalidadas, fora do ano, futuras e alunos inexistentes nao contam", () => {
  const result = buildAnnualPositions(["a", "b"], [
    entry("a", true, start - 1), entry("a", true, end),
    entry("a", false), entry("a", true, NaN), entry("ausente"), entry("b"),
  ], start, end);
  assert.deepEqual({...result}, {b: 1});
});
test("sem presenca nao ganha primeiro lugar e ano novo inicia vazio", () => {
  assert.deepEqual({...buildAnnualPositions(["a"], [], start, end)}, {});
  assert.deepEqual({...buildAnnualPositions(["a"], [entry("a")], end, end + 1)}, {});
});
test("QR e manual tem mesmo peso, dados legados seguem repositorio", () => {
  assert.equal(buildAnnualPositions(["a"], [
    {...entry("a"), source: "manual"},
    {...entry("a"), source: "qrCode"}, entry("a", undefined),
  ], start, end).a, 1);
});
test("acesso apenas ao proprio aluno ou responsavel vinculado e ativo", () => {
  assert(rankAccess("u", {status: "active"}, {userId: "u"}));
  assert(rankAccess("g", {status: "active", roles: {guardian: true}},
    {guardianIds: ["g"]}));
  assert(!rankAccess("u", {status: "inactive"}, {userId: "u"}));
  assert(!rankAccess("x", {status: "active", roles: {admin: true}},
    {userId: "u"}));
  assert(!rankAccess("g", {status: "active", roles: {guardian: true}},
    {guardianIds: ["outro"]}));
  assert(!rankAccess("g", {status: "active"}, {guardianIds: ["g"]}));
});

test("servidor protege dados e reutiliza cache entre alunos", async () => {
  const fs = require("node:fs");
  const path = require("node:path");
  const {stripTypeScriptTypes} = require("node:module");
  const logic = require("../lib/annual_attendance_rank_logic.js");
  class Timestamp {
    constructor(value) { this.value = +value; }
    static fromDate(value) { return new Timestamp(value); }
    toMillis() { return this.value; }
  }
  class HttpsError extends Error {
    constructor(code, message) { super(message); this.code = code; }
  }
  const documents = new Map([
    ["members/u", {status: "active"}],
    ["members/v", {status: "active"}],
    ["students/a", {userId: "u"}],
    ["students/b", {userId: "v"}],
  ]);
  let scans = 0;
  const collection = (name) => ({
    name, query: true,
    doc(id) { return {name: `${name}/${id}`}; },
    where() { return this; }, select() { return this; },
    limit() { return this; },
  });
  const db = {
    collection() { return {doc() { return {collection}; }}; },
    async runTransaction(callback) {
      return callback({
        async get(ref) {
          if (!ref.query) {
            return {exists: documents.has(ref.name),
              data: () => documents.get(ref.name)};
          }
          scans++;
          const entries = ref.name === "students" ? [
            {id: "a"}, {id: "b"},
          ] : [
            {data: () => ({studentId: "a", isValid: true,
              dateTime: Timestamp.fromDate(logic.yearStart(logic.attendanceYear(new Date())))})},
            {data: () => ({studentId: "b", isValid: true,
              dateTime: Timestamp.fromDate(logic.yearStart(logic.attendanceYear(new Date())))})},
          ];
          return {size: entries.length, docs: entries};
        },
        set(ref, value) { documents.set(ref.name, value); },
      });
    },
  };
  const source = fs.readFileSync(path.join(__dirname,
    "../src/annual_attendance_rank.ts"), "utf8");
  const code = stripTypeScriptTypes(source)
    .replace(/^import[\s\S]*?;\n/gm, "")
    .replace("export const", "const");
  const callable = new Function("getFirestore", "Timestamp", "HttpsError",
    "onCall", "attendanceYear", "buildAnnualPositions", "rankAccess", "yearStart",
    code + "\nreturn getAnnualAttendanceRank;")(
    () => db, Timestamp, HttpsError, (_, handler) => handler,
    logic.attendanceYear, logic.buildAnnualPositions, logic.rankAccess,
    logic.yearStart);
  const request = (uid, studentId) => ({auth: {uid},
    data: {academyId: "gb", studentId}});
  await assert.rejects(() => callable({data: {}}),
    (error) => error.code === "unauthenticated");
  await assert.rejects(() => callable(request("u", "b")),
    (error) => error.code === "permission-denied");
  assert.equal(scans, 0);
  const first = await callable(request("u", "a"));
  assert.deepEqual(Object.keys(first).sort(), ["position", "year"]);
  assert.equal(first.position, 1);
  assert.equal(scans, 2);
  assert.equal((await callable(request("v", "b"))).position, 1);
  assert.equal(scans, 2);
  documents.set("members/u", {status: "inactive"});
  await assert.rejects(() => callable(request("u", "a")),
    (error) => error.code === "permission-denied");
});
