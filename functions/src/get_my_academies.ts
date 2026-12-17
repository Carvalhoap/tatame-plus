import {getAuth} from "firebase-admin/auth";
import {getFirestore} from "firebase-admin/firestore";
import {HttpsError, onCall} from "firebase-functions/v2/https";

const roleNames = ["admin", "partner", "teacher", "student", "guardian"];

export function usableMember(data: Record<string, unknown>): boolean {
  const roles = data.roles as Record<string, unknown> | undefined;
  return data.status === "active" &&
    roleNames.some((role) => roles?.[role] === true);
}

export function membershipAcademy(path: string, uid: string): string | null {
  const parts = path.split("/");
  if (parts.length !== 4 || parts[0] !== "academies" ||
      parts[2] !== "members" || parts[3] !== uid ||
      !/^[A-Za-z0-9_-]{1,100}$/.test(parts[1])) {
    return null;
  }
  return parts[1];
}

export const getMyAcademies = onCall(
  {region: "southamerica-east1", timeoutSeconds: 60, memory: "256MiB"},
  async (request): Promise<{academies: Array<{id: string; name: string}>}> => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Entre na sua conta.");
    }
    // Identity is always taken from the token, never from request.data.
    const uid = request.auth.uid;
    const authUser = await getAuth().getUser(uid);
    if (authUser.disabled) {
      throw new HttpsError("permission-denied", "Conta bloqueada.");
    }
    const db = getFirestore();
    const profile = await db.collection("users").doc(uid).get();
    if (!profile.exists) {
      throw new HttpsError("failed-precondition", "Cadastro incompleto.");
    }
    const memberships = await db.collectionGroup("members")
      .where("userId", "==", uid).limit(201).get();
    if (memberships.size > 200) {
      throw new HttpsError(
        "resource-exhausted", "Muitos vínculos nesta conta.",
      );
    }
    const ids = new Set<string>();
    for (const member of memberships.docs) {
      const id = membershipAcademy(member.ref.path, uid);
      if (id && usableMember(member.data())) {
        ids.add(id);
      }
    }
    // Old profiles may predate userId in /members. Probe only known links,
    // plus the original legacy academy, rather than enumerating academies.
    const profileData = profile.data() ?? {};
    const known = Array.isArray(profileData.academyIds) ?
      profileData.academyIds : [];
    const legacyCandidates: unknown[] = [
      profileData.academyId, ...known, "gracie-barra-neves",
    ];
    if (legacyCandidates.length > 202) {
      throw new HttpsError("resource-exhausted", "Muitos vínculos legados.");
    }
    for (const candidate of new Set(legacyCandidates)) {
      if (typeof candidate !== "string" ||
          !/^[A-Za-z0-9_-]{1,100}$/.test(candidate) || ids.has(candidate)) {
        continue;
      }
      const member = await db.collection("academies").doc(candidate)
        .collection("members").doc(uid).get();
      const data = member.data() ?? {};
      if (member.exists && usableMember(data) &&
          (data.userId === undefined || data.userId === uid)) {
        ids.add(candidate);
      }
    }
    const academies = await Promise.all([...ids].map(async (id) => {
      // Recheck each canonical member to handle revocation during discovery.
      const member = await db.collection("academies").doc(id)
        .collection("members").doc(uid).get();
      if (!member.exists || !usableMember(member.data() ?? {})) {
        return null;
      }
      const academy = await db.collection("academies").doc(id).get();
      const data = academy.data() ?? {};
      if (!academy.exists || data.isActive === false ||
          (data.status !== undefined && data.status !== "active")) {
        return null;
      }
      return {id, name: typeof data.name === "string" && data.name.trim() ?
        data.name.trim() : id};
    }));
    return {academies: academies.filter(
      (item): item is {id: string; name: string} => item !== null,
    ).sort((a, b) => a.name.localeCompare(b.name, "pt-BR"))};
  },
);
