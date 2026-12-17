import {initializeApp} from "firebase-admin/app";
import {setGlobalOptions} from "firebase-functions";

initializeApp();

setGlobalOptions({
  maxInstances: 10,
  region: "southamerica-east1",
});

export {
  createAcademyUser,
  syncAcademyMemberProfiles,
} from "./create_academy_user";

export {
  updateAcademyUser,
} from "./update_academy_user";
export {
  selfRegisterUser,
} from "./self_register_user";

export {
  createRegistrationInvite,
} from "./create_registration_invite";

export {
  registerQrAttendance,
} from "./register_qr_attendance";

export {
  deletePaymentProofFile,
} from "./delete_payment_proof_file";
export {
  signLegalDocument,
} from "./sign_legal_document";

export {createEnrollmentAssignment} from "./enrollment_contract";

export {getAnnualAttendanceRank} from "./annual_attendance_rank";

export {getAnnualAttendanceReport} from "./annual_attendance_report";

export {getMyAcademies} from "./get_my_academies";
