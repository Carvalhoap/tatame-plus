import {
  FieldPath, getFirestore, Timestamp,
} from "firebase-admin/firestore";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {attendanceYear, yearStart} from "./annual_attendance_rank_logic";
import {
  buildAttendanceAudit, managerAccess,
} from "./annual_attendance_report_logic";

interface ReportRequest {
  academyId?: unknown;
  year?: unknown;
  studentId?: unknown;
  cursor?: unknown;
  cutoff?: unknown;
}
function identifier(value: unknown): string {
  if (typeof value !== "string" || !/^[A-Za-z0-9_-]{1,150}$/.test(value)) {
    throw new HttpsError("invalid-argument", "Identificador inválido.");
  }
  return value;
}

export const getAnnualAttendanceReport = onCall<ReportRequest>(
  {region: "southamerica-east1", timeoutSeconds: 120, memory: "256MiB"},
  async (request) => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Entre na sua conta.");
    }
    const uid = request.auth.uid;
    const academyId = identifier(request.data?.academyId);
    const now = new Date();
    const year = request.data?.year;
    if (typeof year !== "number" || !Number.isInteger(year) ||
        year < 2000 || year > attendanceYear(now)) {
      throw new HttpsError("invalid-argument", "Ano inválido.");
    }
    const academy = getFirestore().collection("academies").doc(academyId);
    return getFirestore().runTransaction(async (transaction) => {
      const member = await transaction.get(
        academy.collection("members").doc(uid),
      );
      if (!member.exists || !managerAccess(member.data() ?? {})) {
        throw new HttpsError("permission-denied", "Acesso exclusivo à gestão.");
      }
      const start = yearStart(year);
      let end = new Date(Math.min(+yearStart(year + 1), +now + 1));
      if (request.data.studentId !== undefined) {
        const studentId = identifier(request.data.studentId);
        const cutoff = request.data.cutoff;
        if (typeof cutoff !== "string" ||
            !Number.isFinite(Date.parse(cutoff))) {
          throw new HttpsError(
            "invalid-argument", "Data da consulta inválida.",
          );
        }
        end = new Date(Math.min(+end, Date.parse(cutoff) + 1));
        const student = await transaction.get(
          academy.collection("students").doc(studentId),
        );
        if (!student.exists) {
          throw new HttpsError("not-found", "Aluno não encontrado.");
        }
        let query = academy.collection("attendances")
          .where("studentId", "==", studentId)
          .where("dateTime", ">=", Timestamp.fromDate(start))
          .where("dateTime", "<", Timestamp.fromDate(end))
          .orderBy("dateTime").orderBy(FieldPath.documentId());
        if (request.data.cursor !== undefined && request.data.cursor !== null) {
          const cursorId = identifier(request.data.cursor);
          const cursor = await transaction.get(
            academy.collection("attendances").doc(cursorId),
          );
          if (!cursor.exists || cursor.data()?.studentId !== studentId ||
              !(cursor.data()?.dateTime instanceof Timestamp)) {
            throw new HttpsError("invalid-argument", "Página inválida.");
          }
          query = query.startAfter(cursor);
        }
        const records = await transaction.get(query.limit(201));
        const page = records.docs.slice(0, 200);
        return {
          entries: page.map((doc) => {
            const data = doc.data();
            return {
              id: doc.id,
              dateTime: (data.dateTime as Timestamp).toDate().toISOString(),
              classroomId: data.classroomId ?? "",
              source: data.source ?? "import",
              isValid: data.isValid !== false,
            };
          }),
          nextCursor: records.size > 200 ? page[199].id : null,
        };
      }
      const students = await transaction.get(
        academy.collection("students")
          .select("fullName", "status").limit(10001),
      );
      const attendance = await transaction.get(
        academy.collection("attendances")
          .where("dateTime", ">=", Timestamp.fromDate(start))
          .where("dateTime", "<", Timestamp.fromDate(end))
          .select("studentId", "isValid", "dateTime").limit(100001),
      );
      const classrooms = await transaction.get(
        academy.collection("classrooms").select("name").limit(10001),
      );
      if (students.size > 10000 || attendance.size > 100000 ||
          classrooms.size > 10000) {
        throw new HttpsError(
          "resource-exhausted", "Limite da consulta excedido.",
        );
      }
      const audit = buildAttendanceAudit(
        students.docs.map((doc) => ({
          id: doc.id, name: String(doc.data().fullName ?? doc.id),
          status: String(doc.data().status ?? ""),
        })),
        attendance.docs.map((doc) => {
          const data = doc.data();
          return {
            studentId: data.studentId, isValid: data.isValid,
            milliseconds: data.dateTime instanceof Timestamp ?
              data.dateTime.toMillis() : NaN,
          };
        }), +start, +end,
      );
      // Reading the report also refreshes the same cache used by student flags.
      const cacheRef = academy.collection("annualAttendanceCache")
        .doc(`${year}`);
      transaction.set(cacheRef, {
        schemaVersion: 1, generatedAt: Timestamp.fromDate(now),
        positions: audit.positions,
      });
      return {
        year, generatedAt: now.toISOString(), rows: audit.rows,
        invalid: audit.invalid, unlinked: audit.unlinked,
        classrooms: Object.fromEntries(classrooms.docs.map((doc) =>
          [doc.id, String(doc.data().name ?? doc.id)],
        )),
      };
    });
  },
);
