const assert = require("node:assert/strict");
const {test} = require("node:test");
const {buildAttendanceAudit, managerAccess} = require("../lib/annual_attendance_report_logic.js");
const rank = require("../lib/annual_attendance_rank_logic.js");
const start = +rank.yearStart(2026);
const end = +rank.yearStart(2027);
const students = [
  {id: "a", name: "Ana", status: "active"},
  {id: "b", name: "Bruno", status: "inactive"},
  {id: "c", name: "Caio", status: "active"},
  {id: "d", name: "Dora", status: "active"},
];
const entry = (studentId, isValid = true, milliseconds = start) => ({
  studentId, isValid, milliseconds,
});
test("gestao ativa somente: administrador e socio", () => {
  for (const role of ["admin", "partner"]) {
    assert(managerAccess({status: "active", roles: {[role]: true}}));
    assert(!managerAccess({status: "inactive", roles: {[role]: true}}));
  }
  for (const role of ["teacher", "student", "guardian"]) {
    assert(!managerAccess({status: "active", roles: {[role]: true}}));
  }
  assert(!managerAccess({status: "active"}));
});
test("relatorio corresponde exatamente a regra da bandeira", () => {
  const entries = [entry("a"), entry("a"), entry("b"), entry("b"), entry("c")];
  const result = buildAttendanceAudit(students, entries, start, end);
  assert.deepEqual(result.positions, rank.buildAnnualPositions(
    students.map((student) => student.id), entries, start, end));
  assert.deepEqual(result.rows.map((row) => [row.id, row.count, row.position]),
    [["a", 2, 1], ["b", 2, 1], ["c", 1, 3], ["d", 0, null]]);
});
test("separa invalidadas e registros sem aluno da contagem classificada", () => {
  const result = buildAttendanceAudit(students, [
    entry("a"), entry("a", false), entry("removido"), entry("removido", false),
    entry("a", true, start - 1), entry("a", true, end),
  ], start, end);
  assert.equal(result.rows[0].count, 1);
  assert.equal(result.invalid, 2);
  assert.equal(result.unlinked, 1);
});
test("correcao de presenca muda contagem e posicao", () => {
  const result = buildAttendanceAudit(students, [
    entry("a"), entry("a", false), entry("b"), entry("b"),
  ], start, end);
  assert.equal(result.rows[0].id, "b");
  assert.equal(result.rows[1].position, 2);
});
test("ano novo vazio nao classifica alunos sem presenca", () => {
  const result = buildAttendanceAudit(students, [entry("a")], end, end + 1);
  assert(result.rows.every((row) => row.position === null && row.count === 0));
});
test("servidor bloqueia outras contas e atualiza cache igual ao relatorio", async () => {
  const fs = require("node:fs");
  const path = require("node:path");
  const {stripTypeScriptTypes} = require("node:module");
  class Timestamp {
    constructor(date) { this.date = new Date(date); }
    static fromDate(date) { return new Timestamp(date); }
    toDate() { return this.date; }
    toMillis() { return +this.date; }
  }
  class HttpsError extends Error {
    constructor(code, message) { super(message); this.code = code; }
  }
  let member = {status: "active", roles: {admin: true}};
  const writes = [];
  const reads = [];
  const doc = (id, data) => ({id, exists: true, data: () => data});
  const documents = new Map([
    ["students/a", students[0]],
    ["attendances/wrong", {studentId: "b", dateTime: Timestamp.fromDate(new Date())}],
  ]);
  const collection = (name) => ({
    name, query: true,
    doc(id) { return {name: `${name}/${id}`}; },
    select() { return this; }, limit() { return this; },
    where() { return this; }, orderBy() { return this; },
    startAfter() { return this; },
  });
  const db = {
    collection() { return {doc() { return {collection}; }}; },
    async runTransaction(callback) {
      return callback({
        async get(ref) {
          reads.push(ref.name);
          if (!ref.query) {
            const data = ref.name.startsWith("members/") ? member : documents.get(ref.name);
            return {exists: !!data, data: () => data};
          }
          const year = rank.attendanceYear(new Date());
          const docs = ref.name === "students" ? [
            doc("a", {fullName: "Ana", status: "active"}),
            doc("b", {fullName: "Bruno", status: "inactive"}),
          ] : ref.name === "classrooms" ? [doc("room", {name: "GB1"})] : [
            doc("p1", {studentId: "a", dateTime: Timestamp.fromDate(rank.yearStart(year)),
              isValid: true, source: "manual", classroomId: "room"}),
          ];
          return {docs, size: docs.length};
        },
        set(ref, value) { writes.push({name: ref.name, value}); },
      });
    },
  };
  const source = fs.readFileSync(path.join(__dirname,
    "../src/annual_attendance_report.ts"), "utf8");
  const code = stripTypeScriptTypes(source).replace(/^import[\s\S]*?;\n/gm, "")
    .replace("export const", "const");
  const callable = new Function("FieldPath", "getFirestore", "Timestamp", "HttpsError",
    "onCall", "attendanceYear", "yearStart", "buildAttendanceAudit", "managerAccess",
    code + "\nreturn getAnnualAttendanceReport;")(
    {documentId: () => "__name__"}, () => db, Timestamp, HttpsError,
    (_, handler) => handler, rank.attendanceYear, rank.yearStart,
    buildAttendanceAudit, managerAccess);
  const request = {auth: {uid: "u"}, data: {academyId: "gb",
    year: rank.attendanceYear(new Date())}};
  await assert.rejects(() => callable({...request, auth: null}),
    (error) => error.code === "unauthenticated");
  for (const role of ["teacher", "student", "guardian"]) {
    member = {status: "active", roles: {[role]: true}};
    await assert.rejects(() => callable(request),
      (error) => error.code === "permission-denied");
  }
  assert.equal(writes.length, 0);
  assert(reads.every((name) => name.startsWith("members/")));
  member = {status: "active", roles: {partner: true}};
  const result = await callable(request);
  assert.equal(result.rows[0].count, 1);
  assert.equal(result.rows[0].position, 1);
  assert.equal(result.classrooms.room, "GB1");
  assert.deepEqual({...writes[0].value.positions}, {a: 1});
  assert.equal(writes.length, 1);
  const detail = await callable({...request, data: {...request.data,
    studentId: "a", cutoff: result.generatedAt}});
  assert.equal(detail.entries[0].source, "manual");
  assert.equal(detail.nextCursor, null);
  assert.equal(writes.length, 1);
  await assert.rejects(() => callable({...request, data: {...request.data,
    studentId: "a", cutoff: result.generatedAt, cursor: "wrong"}}),
  (error) => error.code === "invalid-argument");
  await assert.rejects(() => callable({...request, data: {...request.data, year: 2099}}),
    (error) => error.code === "invalid-argument");
});
