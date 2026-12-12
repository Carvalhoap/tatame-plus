import {getFirestore, Timestamp} from "firebase-admin/firestore";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {
  attendanceYear, buildAnnualPositions, rankAccess, yearStart,
} from "./annual_attendance_rank_logic";

interface RankRequest {
  academyId?: unknown;
  studentId?: unknown;
}

function identifier(value: unknown): string {
  if (typeof value !== "string" || !/^[A-Za-z0-9_-]{1,150}$/.test(value)) {
    throw new HttpsError("invalid-argument", "Identificador inválido.");
  }
  return value;
}

// Only the callable returns the requested position. Cache is Admin SDK only.
export const getAnnualAttendanceRank = onCall<RankRequest>(
  {region: "southamerica-east1", timeoutSeconds: 120, memory: "256MiB"},
  async (request): Promise<{position: number | null; year: number}> => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Entre na sua conta.");
    }
    const academyId = identifier(request.data?.academyId);
    const studentId = identifier(request.data?.studentId);
    const uid = request.auth.uid;
    const db = getFirestore();
    const academy = db.collection("academies").doc(academyId);
    const now = new Date();
    const year = attendanceYear(now);
    const cacheRef = academy.collection("annualAttendanceCache").doc(`${year}`);
    return db.runTransaction(async (transaction) => {
      const member = await transaction.get(
        academy.collection("members").doc(uid),
      );
      const student = await transaction.get(
        academy.collection("students").doc(studentId),
      );
      if (!member.exists || !student.exists ||
          !rankAccess(uid, member.data() ?? {}, student.data() ?? {})) {
        throw new HttpsError(
          "permission-denied", "Aluno não vinculado à conta.",
        );
      }
      const cache = await transaction.get(cacheRef);
      const data = cache.data();
      const generatedAt = data?.generatedAt;
      const fresh = generatedAt instanceof Timestamp &&
        now.getTime() - generatedAt.toMillis() >= 0 &&
        now.getTime() - generatedAt.toMillis() < 4 * 60 * 1000;
      let positions: Record<string, number>;
      if (fresh && data?.schemaVersion === 1 && data?.positions) {
        positions = data.positions;
      } else {
        const start = yearStart(year);
        const end = new Date(Math.min(
          yearStart(year + 1).getTime(), now.getTime() + 1,
        ));
        const students = await transaction.get(
          academy.collection("students").select().limit(10001),
        );
        const attendance = await transaction.get(
          academy.collection("attendances")
            .where("dateTime", ">=", Timestamp.fromDate(start))
            .where("dateTime", "<", Timestamp.fromDate(end))
            .select("studentId", "isValid", "dateTime").limit(100001),
        );
        if (students.size > 10000 || attendance.size > 100000) {
          throw new HttpsError(
            "resource-exhausted", "Revisão do ranking necessária.",
          );
        }
        positions = buildAnnualPositions(
          students.docs.map((doc) => doc.id),
          attendance.docs.map((doc) => {
            const entry = doc.data();
            return {
              studentId: entry.studentId,
              isValid: entry.isValid,
              milliseconds: entry.dateTime instanceof Timestamp ?
                entry.dateTime.toMillis() : NaN,
            };
          }),
          start.getTime(), end.getTime(),
        );
        transaction.set(cacheRef, {
          schemaVersion: 1, generatedAt: Timestamp.fromDate(now), positions,
        });
      }
      const hasPosition = Object.prototype.hasOwnProperty.call(
        positions, studentId,
      );
      const position = hasPosition ?
        positions[studentId] : null;
      return {position, year};
    });
  },
);
