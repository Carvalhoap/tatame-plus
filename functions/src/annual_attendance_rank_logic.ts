export function attendanceYear(now: Date): number {
  return Number(new Intl.DateTimeFormat("en", {
    timeZone: "America/Sao_Paulo", year: "numeric",
  }).format(now));
}

export function yearStart(year: number): Date {
  return new Date(`${year}-01-01T00:00:00-03:00`);
}

export function buildAnnualPositions(
  studentIds: string[],
  attendances: Array<{
    studentId: unknown; isValid: unknown; milliseconds: number;
  }>,
  start: number,
  end: number,
): Record<string, number> {
  const counts = new Map(studentIds.map((id) => [id, 0]));
  for (const entry of attendances) {
    if (typeof entry.studentId !== "string" ||
        !counts.has(entry.studentId) || entry.isValid === false ||
        !Number.isFinite(entry.milliseconds) ||
        entry.milliseconds < start || entry.milliseconds >= end) {
      continue;
    }
    counts.set(entry.studentId, (counts.get(entry.studentId) ?? 0) + 1);
  }
  const sorted = [...counts.entries()]
    .filter(([, count]) => count > 0)
    .sort((a, b) => b[1] - a[1]);
  const positions: Record<string, number> = Object.create(null);
  let previousCount = -1;
  let position = 0;
  sorted.forEach(([id, count], index) => {
    if (count !== previousCount) {
      position = index + 1;
      previousCount = count;
    }
    positions[id] = position;
  });
  return positions;
}

export function rankAccess(
  uid: string,
  member: Record<string, unknown>,
  student: Record<string, unknown>,
): boolean {
  const roles = member.roles as Record<string, unknown> | undefined;
  return member.status === "active" && (
    student.userId === uid ||
    (roles?.guardian === true && Array.isArray(student.guardianIds) &&
      student.guardianIds.includes(uid))
  );
}
