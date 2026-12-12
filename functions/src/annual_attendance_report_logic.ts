import {buildAnnualPositions} from "./annual_attendance_rank_logic";

export function managerAccess(member: Record<string, unknown>): boolean {
  const roles = member.roles as Record<string, unknown> | undefined;
  return member.status === "active" &&
    (roles?.admin === true || roles?.partner === true);
}

interface AuditStudent {
  id: string;
  name: string;
  status: string;
}
interface AuditAttendance {
  studentId: unknown;
  isValid: unknown;
  milliseconds: number;
}

export function buildAttendanceAudit(
  students: AuditStudent[],
  entries: AuditAttendance[],
  start: number,
  end: number,
) {
  const inPeriod = entries.filter((entry) =>
    Number.isFinite(entry.milliseconds) && entry.milliseconds >= start &&
    entry.milliseconds < end,
  );
  const positions = buildAnnualPositions(
    students.map((student) => student.id), inPeriod, start, end,
  );
  const known = new Set(students.map((student) => student.id));
  const counts = new Map<string, number>();
  let invalid = 0;
  let unlinked = 0;
  for (const entry of inPeriod) {
    if (entry.isValid === false) {
      invalid++;
    } else if (typeof entry.studentId !== "string" ||
        !known.has(entry.studentId)) {
      unlinked++;
    } else {
      counts.set(entry.studentId, (counts.get(entry.studentId) ?? 0) + 1);
    }
  }
  const rows = students.map((student) => ({
    ...student,
    position: positions[student.id] ?? null,
    count: counts.get(student.id) ?? 0,
  })).sort((a, b) =>
    b.count - a.count || a.name.localeCompare(b.name, "pt-BR"),
  );
  return {rows, positions, invalid, unlinked};
}
