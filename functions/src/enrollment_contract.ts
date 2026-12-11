import {createHash} from "node:crypto";
import {getFirestore, Timestamp} from "firebase-admin/firestore";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {PDFDocument, StandardFonts} from "pdf-lib";

export const enrollmentAcceptanceText =
  "Declaro que li o contrato e confirmo o plano, os valores, " +
  "as datas, o vencimento e a forma de pagamento apresentados, " +
  "por meio desta assinatura eletrônica.";

type Row = Record<string, unknown>;
export interface EnrollmentData {
  schemaVersion: number;
  plan: string;
  installmentCents: number;
  installmentCount: number;
  totalCents: number;
  startDate: string;
  dueDay: number;
  endDateExclusive: string | null;
  dueDates: string[];
  paymentMethod: string;
  studentName: string;
  studentBirthDate: string;
  signerName: string;
  signerPhone: string;
  signerRelationship: string;
  cancellationPercent: number;
}

function row(value: unknown): Row {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    throw new HttpsError("invalid-argument", "Dados contratuais inválidos.");
  }
  return value as Row;
}

function textField(data: Row, key: string, max: number): string {
  const value = data[key];
  if (typeof value !== "string" || !value.trim() ||
      value.trim().length > max ||
      Array.from(value).some((c) => c.charCodeAt(0) < 32 ||
        c.charCodeAt(0) === 127)) {
    throw new HttpsError("invalid-argument", `Campo inválido: ${key}.`);
  }
  return value.trim();
}

function id(value: unknown): string {
  if (typeof value !== "string" ||
      !/^[A-Za-z0-9_-]{1,150}$/.test(value)) {
    throw new HttpsError("invalid-argument", "Identificador inválido.");
  }
  return value;
}

function dateValue(value: unknown): string {
  if (typeof value !== "string" ||
      !/^\d{4}-\d{2}-\d{2}$/.test(value)) {
    throw new HttpsError("invalid-argument", "Data de início inválida.");
  }
  const d = new Date(value + "T12:00:00Z");
  if (!Number.isFinite(d.getTime()) ||
      d.toISOString().slice(0, 10) !== value ||
      Number(value.slice(0, 4)) < 2000 ||
      Number(value.slice(0, 4)) > 2100) {
    throw new HttpsError("invalid-argument", "Data de início inválida.");
  }
  return value;
}

export function enrollmentMonth(start: string, offset: number): string {
  dateValue(start);
  const [year, month, day] = start.split("-").map(Number);
  const d = new Date(Date.UTC(year, month - 1 + offset, 1, 12));
  const last = new Date(Date.UTC(
    d.getUTCFullYear(), d.getUTCMonth() + 1, 0, 12,
  )).getUTCDate();
  d.setUTCDate(Math.min(day, last));
  return d.toISOString().slice(0, 10);
}

function birthDate(value: unknown): string {
  if (!(value instanceof Timestamp)) {
    throw new HttpsError(
      "failed-precondition", "Cadastre a data de nascimento do aluno.",
    );
  }
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: "America/Sao_Paulo", year: "numeric",
    month: "2-digit", day: "2-digit",
  }).formatToParts(value.toDate());
  const part = (name: string): string =>
    parts.find((p) => p.type === name)?.value || "";
  return `${part("year")}-${part("month")}-${part("day")}`;
}

function signerRole(student: Row, signer: Row, uid: string): string {
  const birth = birthDate(student.birthDate);
  const now = birthDate(Timestamp.now());
  if (birth > now) {
    throw new HttpsError("failed-precondition", "Nascimento inválido.");
  }
  let age = Number(now.slice(0, 4)) - Number(birth.slice(0, 4));
  if (now.slice(5) < birth.slice(5)) age--;
  if (age >= 18) {
    if (student.userId !== uid) {
      throw new HttpsError("permission-denied", "Assinante adulto inválido.");
    }
    return "student";
  }
  const roles = row(signer.roles);
  if (roles.guardian !== true || !Array.isArray(student.guardianIds) ||
      !student.guardianIds.includes(uid)) {
    throw new HttpsError("permission-denied", "Responsável não vinculado.");
  }
  return "guardian";
}

function makeEnrollment(
  value: unknown, student: Row, signer: Row, role: string,
): EnrollmentData {
  const raw = row(value);
  const allowed = ["plan", "startDate", "paymentMethod",
    "signerPhone", "signerRelationship"];
  if (Object.keys(raw).some((key) => !allowed.includes(key))) {
    throw new HttpsError("invalid-argument", "Campo contratual não permitido.");
  }
  const plan = textField(raw, "plan", 20);
  if (!["monthly", "annual"].includes(plan)) {
    throw new HttpsError("invalid-argument", "Selecione mensal ou anual.");
  }
  const paymentMethod = textField(raw, "paymentMethod", 20);
  if (!["pix", "cash", "card", "bankTransfer", "other"]
    .includes(paymentMethod)) {
    throw new HttpsError("invalid-argument", "Forma de pagamento inválida.");
  }
  const signerPhone = textField(raw, "signerPhone", 30);
  const digits = signerPhone.replace(/\D/g, "");
  if (digits.length < 8 || digits.length > 15) {
    throw new HttpsError("invalid-argument", "Telefone inválido.");
  }
  const startDate = dateValue(raw.startDate);
  const annual = plan === "annual";
  const installmentCents = annual ? 14990 : 16990;
  const installmentCount = annual ? 12 : 1;
  return {
    schemaVersion: 1, plan, installmentCents, installmentCount,
    totalCents: installmentCents * installmentCount,
    startDate, dueDay: Number(startDate.slice(8)),
    endDateExclusive: annual ? enrollmentMonth(startDate, 12) : null,
    dueDates: Array.from({length: installmentCount},
      (_, index) => enrollmentMonth(startDate, index)),
    paymentMethod,
    studentName: textField(student, "fullName", 150),
    studentBirthDate: birthDate(student.birthDate),
    signerName: textField({name: signer.displayName || signer.name},
      "name", 150),
    signerPhone,
    signerRelationship: role === "student" ? "Próprio aluno" :
      textField(raw, "signerRelationship", 80),
    cancellationPercent: annual ? 10 : 0,
  };
}

export function enrollmentHash(data: EnrollmentData): string {
  return createHash("sha256").update(JSON.stringify(data)).digest("hex");
}

export function validateEnrollmentForSigning(
  documentType: string, assignment: Row, acceptedHash: unknown,
): EnrollmentData | null {
  if (documentType !== "enrollmentContract") return null;
  if (typeof assignment.enrollmentPreparedBy !== "string" ||
      !(assignment.enrollmentPreparedAt instanceof Timestamp)) {
    throw new HttpsError("failed-precondition",
      "Peça à administração uma nova atribuição com os dados contratuais.");
  }
  const saved = row(assignment.enrollmentData);
  const canonical = makeEnrollment({
    plan: saved.plan, startDate: saved.startDate,
    paymentMethod: saved.paymentMethod, signerPhone: saved.signerPhone,
    signerRelationship: saved.signerRelationship,
  }, {
    fullName: saved.studentName,
    birthDate: Timestamp.fromDate(new Date(
      String(saved.studentBirthDate) + "T12:00:00Z",
    )),
  }, {displayName: saved.signerName},
  String(assignment.requiredSignerRole));
  const hash = enrollmentHash(canonical);
  if (Object.keys(canonical).length !== Object.keys(saved).length ||
      Object.entries(canonical).some(([key, value]) =>
        JSON.stringify(value) !== JSON.stringify(saved[key])) ||
      hash !== assignment.enrollmentDataSha256 || acceptedHash !== hash) {
    throw new HttpsError("failed-precondition",
      "Os dados contratuais mudaram ou são inválidos. Reabra o documento.");
  }
  if (canonical.studentName !== assignment.studentName) {
    throw new HttpsError("failed-precondition", "Aluno contratual inválido.");
  }
  return canonical;
}

export const createEnrollmentAssignment = onCall({
  region: "southamerica-east1", enforceAppCheck: false,
  maxInstances: 10, timeoutSeconds: 60,
}, async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Entre novamente.");
  }
  const input = row(request.data);
  const academyId = id(input.academyId);
  const assignmentId = id(input.assignmentId);
  const documentId = id(input.documentId);
  const studentId = id(input.studentId);
  const signerUid = id(input.signerUserId);
  const actorUid = request.auth.uid;
  const db = getFirestore();
  const academy = db.collection("academies").doc(academyId);
  const assignmentRef = academy.collection("documentAssignments")
    .doc(assignmentId);
  return db.runTransaction(async (tx) => {
    const adminSnap = await tx.get(
      academy.collection("members").doc(actorUid),
    );
    const admin = adminSnap.data();
    if (!admin || admin.status !== "active" ||
        row(admin.roles).admin !== true) {
      throw new HttpsError("permission-denied",
        "Somente administradores ativos podem preparar contratos.");
    }
    const [studentSnap, signerSnap, docSnap, priorSnap,
      assignmentsSnap] = await Promise.all([
      tx.get(academy.collection("students").doc(studentId)),
      tx.get(academy.collection("members").doc(signerUid)),
      tx.get(academy.collection("legalDocuments").doc(documentId)),
      tx.get(assignmentRef),
      tx.get(academy.collection("documentAssignments")
        .where("studentId", "==", studentId)),
    ]);
    if (!studentSnap.exists || !signerSnap.exists || !docSnap.exists) {
      throw new HttpsError("not-found", "Aluno, assinante ou PDF ausente.");
    }
    const student = row(studentSnap.data());
    const signer = row(signerSnap.data());
    const document = row(docSnap.data());
    if (student.status !== "active" || signer.status !== "active") {
      throw new HttpsError("failed-precondition", "Aluno ou acesso inativo.");
    }
    const now = Timestamp.now();
    if (document.type !== "enrollmentContract" ||
        document.status !== "published" ||
        (document.effectiveAt instanceof Timestamp &&
          now.toMillis() < document.effectiveAt.toMillis()) ||
        (document.expiresAt instanceof Timestamp &&
          now.toMillis() >= document.expiresAt.toMillis())) {
      throw new HttpsError("failed-precondition", "Contrato não vigente.");
    }
    const role = signerRole(student, signer, signerUid);
    const enrollment = makeEnrollment(input.enrollmentData,
      student, signer, role);
    const hash = enrollmentHash(enrollment);
    const version = textField(document, "version", 30);
    if (priorSnap.exists) {
      const prior = row(priorSnap.data());
      if (prior.documentId === documentId &&
          prior.documentVersion === version && prior.studentId === studentId &&
          prior.assignedSignerUserId === signerUid &&
          prior.assignedBy === actorUid &&
          prior.enrollmentDataSha256 === hash) {
        return {success: true, alreadyCreated: true};
      }
      throw new HttpsError("already-exists", "Identificador já utilizado.");
    }
    if (assignmentsSnap.docs.some((snap) => {
      const a = snap.data();
      return a.documentId === documentId && a.documentVersion === version &&
        a.status !== "expired";
    })) {
      throw new HttpsError("already-exists",
        "O aluno já possui uma atribuição desta versão do contrato.");
    }
    tx.create(assignmentRef, {
      documentId, documentVersion: version, studentId,
      studentName: enrollment.studentName, requiredSignerRole: role,
      assignedSignerUserId: signerUid, status: "pending", assignedAt: now,
      signedAt: null, expiresAt: document.expiresAt || null,
      assignedBy: actorUid, enrollmentData: enrollment,
      enrollmentDataSha256: hash, enrollmentPreparedBy: actorUid,
      enrollmentPreparedAt: now,
    });
    return {success: true, alreadyCreated: false};
  });
});

export async function appendEnrollmentPdf(
  pdf: PDFDocument, data: EnrollmentData, assignmentId: string,
  dataHash: string,
): Promise<void> {
  const font = await pdf.embedFont(StandardFonts.Helvetica);
  const bold = await pdf.embedFont(StandardFonts.HelveticaBold);
  let page = pdf.addPage([595.28, 841.89]);
  let y = 780;
  let number = 1;
  const header = (): void => {
    page.drawText(`DADOS DA CONTRATACAO - ${number}`, {
      x: 48, y: 807, size: 12, font: bold,
    });
    page.drawText(`Atribuicao: ${assignmentId}`, {
      x: 48, y: 32, size: 7, font,
    });
  };
  header();
  const line = (value: string): void => {
    if (y < 65) {
      page = pdf.addPage([595.28, 841.89]);
      y = 780; number++; header();
    }
    page.drawText(value, {x: 48, y, size: 12, font});
    y -= 17;
  };
  const write = (value: string): void => {
    const normalized = value.normalize("NFD")
      .replace(/[\u0300-\u036f]/g, "")
      .replace(/[^\x20-\x7e]/g, "?");
    let current = "";
    for (const char of normalized) {
      if (font.widthOfTextAtSize(current + char, 12) > 490) {
        line(current); current = "";
      }
      current += char;
    }
    line(current); y -= 5;
  };
  const date = (value: string): string =>
    value.split("-").reverse().join("/");
  const money = (cents: number): string =>
    `R$ ${(cents / 100).toFixed(2).replace(".", ",")}`;
  const methods: Record<string, string> = {
    pix: "Pix", cash: "Dinheiro", card: "Cartao",
    bankTransfer: "Transferencia bancaria", other: "Outro meio acordado",
  };
  write(`Aluno: ${data.studentName}`);
  write(`Nascimento: ${date(data.studentBirthDate)}`);
  write(`Contratante: ${data.signerName}`);
  write(`Vinculo: ${data.signerRelationship}`);
  write(`Telefone: ${data.signerPhone}`);
  write(`PLANO ESCOLHIDO: ${data.plan === "annual" ? "ANUAL" : "MENSAL"}`);
  write(`Inicio: ${date(data.startDate)}`);
  write(`Vencimento: dia ${data.dueDay}; ultimo dia se inexistente no mes.`);
  write(`Forma de pagamento: ${methods[data.paymentMethod]}`);
  if (data.plan === "annual") {
    write(`12 parcelas de ${money(data.installmentCents)}; ` +
      `total de ${money(data.totalCents)}.`);
    write("Vigencia: 12 meses, ate a vespera de " +
      `${date(data.endDateExclusive!)} (termino exclusivo).`);
    write("Multa por desistencia antecipada: 10% do periodo restante, " +
      "conforme as condicoes e excecoes do contrato.");
    data.dueDates.forEach((d, i) =>
      write(`Parcela ${i + 1}: ${date(d)} - ${money(data.installmentCents)}`));
  } else {
    write(`Mensalidade: ${money(data.installmentCents)}; sem fidelidade.`);
    write("Cancelamento ao fim do periodo pago, sem multa rescisoria.");
    write(`Primeiro vencimento: ${date(data.dueDates[0])}`);
  }
  write("Nao ha taxa adicional de matricula. O primeiro pagamento " +
    "corresponde a primeira mensalidade ou parcela.");
  write("Somente as condicoes do plano escolhido se aplicam. " +
    "Nao integra este registro um quadro de horarios fixos.");
  write(enrollmentAcceptanceText);
  write(`SHA-256 dos dados contratuais: ${dataHash}`);
}
