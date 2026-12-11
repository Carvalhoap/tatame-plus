const {test} = require('node:test');
const assert = require('node:assert/strict');
const {Timestamp} = require('firebase-admin/firestore');
const {PDFDocument} = require('pdf-lib');
const {
  enrollmentMonth, enrollmentHash,
  validateEnrollmentForSigning, appendEnrollmentPdf,
} = require('../lib/enrollment_contract.js');

const monthly = {
  schemaVersion: 1, plan: 'monthly', installmentCents: 16990,
  installmentCount: 1, totalCents: 16990,
  startDate: '2026-01-31', dueDay: 31, endDateExclusive: null,
  dueDates: ['2026-01-31'], paymentMethod: 'pix',
  studentName: 'Aluno de Teste', studentBirthDate: '2013-10-07',
  signerName: 'Responsavel de Teste', signerPhone: '21993249963',
  signerRelationship: 'Pai', cancellationPercent: 0,
};
const annual = {
  ...monthly, plan: 'annual', installmentCents: 14990,
  installmentCount: 12, totalCents: 179880,
  endDateExclusive: '2027-01-31', cancellationPercent: 10,
  dueDates: Array.from({length: 12}, (_, i) =>
    enrollmentMonth('2026-01-31', i)),
};
function assignment(data) {
  return {
    studentName: data.studentName, requiredSignerRole: 'guardian',
    enrollmentData: data, enrollmentDataSha256: enrollmentHash(data),
    enrollmentPreparedBy: 'admin', enrollmentPreparedAt: Timestamp.now(),
  };
}

test('vencimento 31 ajusta fevereiro e volta ao dia original em marco', () => {
  assert.equal(enrollmentMonth('2026-01-31', 1), '2026-02-28');
  assert.equal(enrollmentMonth('2026-01-31', 2), '2026-03-31');
  assert.equal(enrollmentMonth('2024-01-31', 1), '2024-02-29');
  assert.equal(enrollmentMonth('2024-02-29', 12), '2025-02-28');
  assert.throws(() => enrollmentMonth('2026-02-31', 1));
});
test('mensal e anual preservam os precos aprovados', () => {
  for (const data of [monthly, annual]) {
    const a = assignment(data);
    assert.deepEqual(validateEnrollmentForSigning(
      'enrollmentContract', a, a.enrollmentDataSha256), data);
  }
});
test('ordem de campos do Firestore nao altera a validacao', () => {
  const a = assignment(annual);
  a.enrollmentData = Object.fromEntries(Object.entries(annual).reverse());
  assert.deepEqual(validateEnrollmentForSigning(
    'enrollmentContract', a, a.enrollmentDataSha256), annual);
});
test('rejeita preco alterado e hash de condicoes nao conferidas', () => {
  const a = assignment(annual);
  assert.throws(() => validateEnrollmentForSigning(
    'enrollmentContract', a, '0'.repeat(64)));
  a.enrollmentData = {...annual, totalCents: 1};
  assert.throws(() => validateEnrollmentForSigning(
    'enrollmentContract', a, a.enrollmentDataSha256));
});
test('bloqueia contratos sem preparo administrativo e preserva outros termos', () => {
  assert.throws(() => validateEnrollmentForSigning('enrollmentContract', {}, null));
  assert.equal(validateEnrollmentForSigning('healthAndEmergency', {}, null), null);
});
test('gera anexo do contrato e salva um PDF valido nos dois planos', async () => {
  for (const data of [monthly, annual]) {
    const pdf = await PDFDocument.create();
    pdf.addPage();
    await appendEnrollmentPdf(pdf, data, 'atribuicao-teste', enrollmentHash(data));
    const reopened = await PDFDocument.load(await pdf.save());
    assert(reopened.getPageCount() >= 2);
  }
});
